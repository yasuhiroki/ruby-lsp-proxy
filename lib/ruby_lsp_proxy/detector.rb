# frozen_string_literal: true

require "json"

module RubyLspProxy
  class Detector
    COMPOSE_FILENAMES = %w[compose.yaml compose.yml docker-compose.yaml docker-compose.yml].freeze
    PREFERRED_COMPOSE_SERVICES = %w[app web rails ruby backend api].freeze

    def initialize(local_root:, runner: CommandRunner.new)
      @local_root = PathUtils.normalize_path(local_root)
      @runner = runner
    end

    def detect
      detect_compose || detect_docker || detect_local
    end

    private

    def detect_compose
      candidates = collect_compose_candidates
      return nil if candidates.empty?

      [
        ["docker-compose-bundle", %w[bundle exec ruby-lsp]],
        ["docker-compose", %w[ruby-lsp]]
      ].each do |mode, lsp_cmd|
        candidates.each do |candidate|
          cmd = [*candidate[:base_cmd], "exec", "-T", "-w", candidate[:remote_root], candidate[:service], *lsp_cmd]
          next unless @runner.probe([*cmd, "--version"], chdir: @local_root)

          return build_target(
            mode: mode,
            cmd: cmd,
            remote_root: candidate[:remote_root],
            container_id: candidate[:container_id],
            mounts: candidate[:mounts]
          )
        end
      end

      nil
    end

    def detect_docker
      candidates = collect_docker_candidates
      return nil if candidates.empty?

      [
        ["docker-exec-bundle", %w[bundle exec ruby-lsp]],
        ["docker-exec", %w[ruby-lsp]]
      ].each do |mode, lsp_cmd|
        candidates.each do |candidate|
          probe_cmd = ["docker", "exec", "-w", candidate[:remote_root], candidate[:container], *lsp_cmd, "--version"]
          next unless @runner.probe(probe_cmd)

          cmd = ["docker", "exec", "-i", "-w", candidate[:remote_root], candidate[:container], *lsp_cmd]
          return build_target(
            mode: mode,
            cmd: cmd,
            remote_root: candidate[:remote_root],
            container_id: candidate[:container_id],
            mounts: candidate[:mounts]
          )
        end
      end

      nil
    end

    def detect_local
      if @runner.command_exists?("bundle") && File.file?(File.join(@local_root, "Gemfile"))
        cmd = %w[bundle exec ruby-lsp]
        return build_target(mode: "local-bundle", cmd: cmd, remote_root: @local_root) if @runner.probe([*cmd, "--version"], chdir: @local_root)
      end

      if @runner.command_exists?("ruby-lsp")
        cmd = %w[ruby-lsp]
        return build_target(mode: "local", cmd: cmd, remote_root: @local_root) if @runner.probe([*cmd, "--version"], chdir: @local_root)
      end

      nil
    end

    def build_target(mode:, cmd:, remote_root:, container_id: nil, mounts: nil)
      {
        mode: mode,
        cmd: cmd,
        local_root: @local_root,
        remote_root: remote_root,
        container_id: container_id,
        mounts: mounts || [{ local: @local_root, remote: remote_root }]
      }
    end

    def compose_file_present?
      COMPOSE_FILENAMES.any? { |name| File.file?(File.join(@local_root, name)) }
    end

    def inspect_containers(ids_or_names)
      return [] if ids_or_names.empty?

      stdout, _stderr, ok = @runner.capture(["docker", "inspect", *ids_or_names])
      return [] unless ok

      parsed = JSON.parse(stdout)
      parsed.is_a?(Array) ? parsed : []
    rescue JSON::ParserError
      []
    end

    def resolve_container_remote_root(container_inspect)
      from_mount = PathUtils.resolve_remote_from_mounts(container_inspect["Mounts"], @local_root)
      return from_mount if from_mount

      workdir = container_inspect.dig("Config", "WorkingDir").to_s
      return PathUtils.normalize_path(workdir) unless workdir.empty?

      @local_root
    end

    def build_candidate_mounts(container_inspect, remote_root)
      mounts = PathUtils.extract_bind_mounts(container_inspect["Mounts"])
      return mounts if mounts.any? { |m| m[:local] == @local_root }

      [{ local: @local_root, remote: remote_root }] + mounts
    end

    def collect_compose_candidates
      return [] unless @runner.command_exists?("docker")
      return [] unless compose_file_present?

      base_cmd = %w[docker compose]
      stdout, _stderr, ok = @runner.capture([*base_cmd, "ps", "--status", "running", "--services"], chdir: @local_root)
      return [] unless ok

      running_services = stdout.lines.map(&:strip).reject(&:empty?)
      return [] if running_services.empty?

      prioritized = PREFERRED_COMPOSE_SERVICES.select { |s| running_services.include?(s) }
      services = prioritized + (running_services - prioritized)

      candidates = []
      services.each do |service|
        cid_out, _err, cid_ok = @runner.capture([*base_cmd, "ps", "-q", service], chdir: @local_root)
        next unless cid_ok

        cid = cid_out.lines.map(&:strip).reject(&:empty?).first
        next unless cid

        container_inspect = inspect_containers([cid]).first
        next unless container_inspect

        remote_root = resolve_container_remote_root(container_inspect)
        candidates << {
          base_cmd: base_cmd,
          service: service,
          remote_root: remote_root,
          container_id: container_inspect["Id"].to_s.empty? ? cid : container_inspect["Id"].to_s,
          mounts: build_candidate_mounts(container_inspect, remote_root)
        }
      end
      candidates
    end

    def collect_docker_candidates
      return [] unless @runner.command_exists?("docker")

      ps_out, _err, ps_ok = @runner.capture(%w[docker ps -q])
      return [] unless ps_ok

      ids = ps_out.lines.map(&:strip).reject(&:empty?)
      return [] if ids.empty?

      exact_matches = []
      prefix_matches = []
      inspect_containers(ids).each do |container_inspect|
        mounts = container_inspect["Mounts"]
        matched_remote = PathUtils.resolve_remote_from_mounts(mounts, @local_root)
        next unless matched_remote

        name = container_inspect["Name"].to_s.sub(%r{\A/}, "")
        next if name.empty?

        bind_mounts = PathUtils.extract_bind_mounts(mounts)
        is_exact = bind_mounts.any? { |m| m[:local] == @local_root }
        container_id = container_inspect["Id"].to_s.empty? ? name : container_inspect["Id"].to_s

        entry = {
          container: name,
          remote_root: matched_remote,
          container_id: container_id,
          mounts: build_candidate_mounts(container_inspect, matched_remote)
        }
        if is_exact
          exact_matches << entry
        else
          prefix_matches << entry
        end
      end

      exact_matches + prefix_matches
    end
  end
end
