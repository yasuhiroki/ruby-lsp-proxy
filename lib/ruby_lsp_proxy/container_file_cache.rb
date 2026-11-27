# frozen_string_literal: true

require "fileutils"
require "securerandom"
require "stringio"

module RubyLspProxy
  class ContainerFileCache
    MAX_FILE_BYTES = 5 * 1024 * 1024
    MAX_BATCH_FILES = 100

    FETCH_SCRIPT = format(<<~'RUBY', max_bytes: MAX_FILE_BYTES).freeze
      max = %<max_bytes>d
      STDOUT.binmode
      ARGV.each do |path|
        begin
          next unless File.file?(path) && File.readable?(path)
          next if File.size(path) > max

          content = File.binread(path)
          path_bytes = path.b
          STDOUT.write("#{path_bytes.bytesize} #{content.bytesize}\n")
          STDOUT.write(path_bytes)
          STDOUT.write(content)
        rescue SystemCallError
          next
        end
      end
    RUBY

    def initialize(container_id:, cache_dir:, runner: CommandRunner.new, logger: nil)
      @container_id = container_id.to_s
      @cache_dir = PathUtils.normalize_path(cache_dir)
      @runner = runner
      @logger = logger
      @container_cache_root = PathUtils.normalize_path(File.join(@cache_dir, safe_container_segment(@container_id)))
      @missing_paths = {}
      @mutex = Mutex.new
    end

    attr_reader :container_id, :container_cache_root

    def local_path_for(remote_path)
      return nil unless remote_path.is_a?(String) && remote_path.start_with?("/")

      normalized = File.expand_path(remote_path, "/")
      return nil if normalized == "/" || !normalized.start_with?("/")

      rel = normalized[1..-1]
      dest = PathUtils.normalize_path(File.join(@container_cache_root, rel))
      return nil unless dest.start_with?("#{@container_cache_root}/")

      dest
    end

    def remote_path_for(local_path)
      return nil unless local_path.is_a?(String)

      normalized = PathUtils.normalize_path(local_path)
      prefix = "#{@container_cache_root}/"
      return nil unless normalized.start_with?(prefix)

      "/#{normalized[prefix.length..-1]}"
    end

    def cached?(remote_path)
      dest = local_path_for(remote_path)
      !dest.nil? && File.file?(dest)
    end

    def fetch(remote_path)
      return nil unless remote_path.is_a?(String) && remote_path.start_with?("/")

      normalized = File.expand_path(remote_path, "/")
      fetch_many([normalized])[normalized]
    end

    def fetch_many(remote_paths)
      return {} if remote_paths.nil? || remote_paths.empty?

      result, to_fetch = partition_cached_and_pending(remote_paths)
      return result if to_fetch.empty?

      to_fetch.each_slice(MAX_BATCH_FILES) do |batch|
        fetch_batch(batch, result)
      end

      result
    end

    private

    def partition_cached_and_pending(remote_paths)
      result = {}
      to_fetch = []
      seen = {}

      remote_paths.each do |raw_path|
        next unless raw_path.is_a?(String) && raw_path.start_with?("/")

        normalized = File.expand_path(raw_path, "/")
        next if seen[normalized]

        seen[normalized] = true
        dest = local_path_for(normalized)
        next unless dest

        if File.file?(dest)
          result[normalized] = dest
        elsif !missing?(normalized)
          to_fetch << normalized
        end
      end

      [result, to_fetch]
    end

    def fetch_batch(batch, result)
      cmd = ["docker", "exec", @container_id, "ruby", "-e", FETCH_SCRIPT, "--", *batch]
      stdout, stderr, ok = @runner.capture(cmd)
      unless ok
        @logger&.log("Cache fetch failed for container #{@container_id}: #{stderr.to_s.strip}")
        return
      end

      fetched = parse_batch_output(stdout)
      fetched.each do |remote_path, content_bytes|
        dest = local_path_for(remote_path)
        next unless dest
        next if File.directory?(dest)

        begin
          write_readonly_atomically(dest, content_bytes)
          result[remote_path] = dest
        rescue SystemCallError => e
          @logger&.log("Cache write failed for #{dest}: #{e.message}")
        end
      end

      @mutex.synchronize do
        batch.each do |path|
          @missing_paths[path] = true unless fetched.key?(path)
        end
      end
    end

    def missing?(path)
      @mutex.synchronize { @missing_paths.key?(path) }
    end

    def safe_container_segment(container_id)
      trimmed = container_id.strip
      return trimmed[0, 12].downcase if trimmed.match?(/\A[0-9a-f]{12,}\z/i)

      sanitized = trimmed.gsub(/[^A-Za-z0-9._-]/, "_")[0, 64]
      sanitized.nil? || sanitized.empty? ? "default" : sanitized
    end

    def parse_batch_output(stdout)
      io = StringIO.new(stdout.b)
      parsed = {}

      while (header = io.gets("\n"))
        match = /\A(\d+) (\d+)\z/.match(header.strip)
        break unless match

        path_len = match[1].to_i
        content_len = match[2].to_i
        path_bytes = io.read(path_len)
        break if path_bytes.nil? || path_bytes.bytesize < path_len

        content_bytes = io.read(content_len)
        break if content_bytes.nil? || content_bytes.bytesize < content_len

        path = path_bytes.force_encoding("UTF-8")
        next unless path.valid_encoding?

        parsed[path] = content_bytes
      end

      parsed
    end

    def write_readonly_atomically(dest, content_bytes)
      dir = File.dirname(dest)
      FileUtils.mkdir_p(dir)
      staging_path = File.join(dir, ".tmp.#{Process.pid}.#{SecureRandom.hex(6)}")
      File.binwrite(staging_path, content_bytes)
      File.chmod(0o444, staging_path)
      File.rename(staging_path, dest)
    ensure
      FileUtils.rm_f(staging_path) if staging_path
    end
  end
end
