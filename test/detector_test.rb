# frozen_string_literal: true

require_relative "test_helper"

class DetectorTest < Minitest::Test
  include TestHelpers

  def test_detects_docker_compose_preferred_service_with_mounts_and_container_id
    Dir.mktmpdir do |dir|
      File.write(File.join(dir, "compose.yaml"), "services:\n  web:\n")
      inspect_json = JSON.generate([
        {
          "Id" => "9988776655443322",
          "Name" => "/proj-web-1",
          "Mounts" => [
            { "Type" => "bind", "Source" => dir, "Destination" => "/app" },
            { "Type" => "bind", "Source" => "/Users/dev/shared_gem", "Destination" => "/gems/shared" }
          ]
        }
      ])

      runner = FakeRunner.new(
        commands: %w[docker],
        captures: {
          %w[docker compose ps --status running --services] => ["db\nweb\n", "", true],
          %w[docker compose ps -q web] => ["9988776655443322\n", "", true],
          %w[docker inspect 9988776655443322] => [inspect_json, "", true]
        },
        probes: {
          %w[docker compose exec -T -w /app web bundle exec ruby-lsp --version] => true
        }
      )

      target = RubyLspProxy::Detector.new(local_root: dir, runner: runner).detect

      assert_equal "docker-compose-bundle", target[:mode]
      assert_equal %w[docker compose exec -T -w /app web bundle exec ruby-lsp], target[:cmd]
      assert_equal "/app", target[:remote_root]
      assert_equal "9988776655443322", target[:container_id]
      assert_equal [
        { local: RubyLspProxy::PathUtils.normalize_path(dir), remote: "/app" },
        { local: "/Users/dev/shared_gem", remote: "/gems/shared" }
      ], target[:mounts]
      refute runner.captures.any? { |cmd, _| cmd == %w[docker ps -q] }
    end
  end

  def test_detects_docker_exec_fallback_to_non_bundle_ruby_lsp
    Dir.mktmpdir do |dir|
      inspect_json = JSON.generate([
        {
          "Id" => "aabbccddeeff1122",
          "Name" => "/ruby-lsp",
          "State" => { "Running" => true },
          "Mounts" => [
            { "Type" => "bind", "Source" => dir, "Destination" => "/app" }
          ]
        }
      ])

      runner = FakeRunner.new(
        commands: %w[docker],
        captures: {
          %w[docker ps -q] => ["aabbccddeeff1122\n", "", true],
          %w[docker inspect aabbccddeeff1122] => [inspect_json, "", true]
        },
        probes: {
          %w[docker exec -w /app ruby-lsp bundle exec ruby-lsp --version] => false,
          %w[docker exec -w /app ruby-lsp ruby-lsp --version] => true
        }
      )

      target = RubyLspProxy::Detector.new(local_root: dir, runner: runner).detect

      assert_equal "docker-exec", target[:mode]
      assert_equal %w[docker exec -i -w /app ruby-lsp ruby-lsp], target[:cmd]
      assert_equal "/app", target[:remote_root]
      assert_equal "aabbccddeeff1122", target[:container_id]
    end
  end

  def test_detects_local_bundle_and_local_ruby_lsp
    Dir.mktmpdir do |dir|
      File.write(File.join(dir, "Gemfile"), "source 'https://rubygems.org'\n")

      runner = FakeRunner.new(
        commands: %w[bundle ruby-lsp],
        probes: {
          %w[bundle exec ruby-lsp --version] => false,
          %w[ruby-lsp --version] => true
        }
      )
      target = RubyLspProxy::Detector.new(local_root: dir, runner: runner).detect

      assert_equal "local", target[:mode]
      assert_equal %w[ruby-lsp], target[:cmd]
      assert_nil target[:container_id]
    end
  end

  def test_ignores_container_mounting_parent_directory_and_falls_back_to_local_bundle
    Dir.mktmpdir do |parent_dir|
      subproject_dir = File.join(parent_dir, "local-bundle")
      Dir.mkdir(subproject_dir)
      File.write(File.join(subproject_dir, "Gemfile"), "source 'https://rubygems.org'\ngem 'ruby-lsp'\n")

      inspect_json = JSON.generate([
        {
          "Id" => "de7e5c33afab0000",
          "Name" => "/parent-container",
          "State" => { "Running" => true },
          "Mounts" => [
            { "Type" => "bind", "Source" => parent_dir, "Destination" => "/app" }
          ]
        }
      ])

      runner = FakeRunner.new(
        commands: %w[docker bundle],
        captures: {
          %w[docker ps -q] => ["de7e5c33afab0000\n", "", true],
          %w[docker inspect de7e5c33afab0000] => [inspect_json, "", true]
        },
        probes: {
          %w[bundle exec ruby-lsp --version] => true
        }
      )

      target = RubyLspProxy::Detector.new(local_root: subproject_dir, runner: runner).detect

      assert_equal "local-bundle", target[:mode]
      assert_equal %w[bundle exec ruby-lsp], target[:cmd]
      assert_nil target[:container_id]
      assert runner.probes.none? { |cmd, _| cmd.first == "docker" }
    end
  end
end
