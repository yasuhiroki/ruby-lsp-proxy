# frozen_string_literal: true

require "open3"
require "rbconfig"
require_relative "test_helper"

class ContainerFileCacheTest < Minitest::Test
  include TestHelpers

  def test_fetch_many_writes_readonly_files_and_uses_cache_on_subsequent_calls
    Dir.mktmpdir do |cache_dir|
      remote_a = "/usr/local/bundle/gems/thor-1.5.0/lib/thor.rb"
      remote_b = "/usr/local/lib/ruby/3.4.0/json.rb"
      container_id = "abcdef1234567890fedcba"

      expected_cmd = [
        "docker", "exec", container_id, "ruby", "-e",
        RubyLspProxy::ContainerFileCache::FETCH_SCRIPT, "--",
        remote_a, remote_b
      ]
      payload = encode_batch_payload(remote_a => "class Thor\nend\n", remote_b => "module JSON\nend\n")
      runner = FakeRunner.new(captures: { expected_cmd => [payload, "", true] })

      cache = RubyLspProxy::ContainerFileCache.new(container_id: container_id, cache_dir: cache_dir, runner: runner)
      result = cache.fetch_many([remote_a, remote_b, remote_a])

      local_a = File.join(cache_dir, "abcdef123456", "usr/local/bundle/gems/thor-1.5.0/lib/thor.rb")
      local_b = File.join(cache_dir, "abcdef123456", "usr/local/lib/ruby/3.4.0/json.rb")
      assert_equal({ remote_a => local_a, remote_b => local_b }, result)
      assert_equal "class Thor\nend\n", File.read(local_a)
      assert_equal 0o444, File.stat(local_a).mode & 0o777
      assert_equal 1, runner.captures.size
      assert_equal remote_a, cache.remote_path_for(local_a)

      assert_equal local_a, cache.fetch(remote_a)
      assert_equal 1, runner.captures.size
    end
  end

  def test_fetch_many_slices_batches_over_max_batch_files
    Dir.mktmpdir do |cache_dir|
      container_id = "abcdef123456"
      total = RubyLspProxy::ContainerFileCache::MAX_BATCH_FILES + 5
      paths = (1..total).map { |i| "/gems/file_#{i}.rb" }

      batch1 = paths[0, RubyLspProxy::ContainerFileCache::MAX_BATCH_FILES]
      batch2 = paths[RubyLspProxy::ContainerFileCache::MAX_BATCH_FILES, 5]
      cmd1 = ["docker", "exec", container_id, "ruby", "-e", RubyLspProxy::ContainerFileCache::FETCH_SCRIPT, "--", *batch1]
      cmd2 = ["docker", "exec", container_id, "ruby", "-e", RubyLspProxy::ContainerFileCache::FETCH_SCRIPT, "--", *batch2]

      runner = FakeRunner.new(captures: {
        cmd1 => [encode_batch_payload(batch1.each_with_object({}) { |p, h| h[p] = "# #{p}\n" }), "", true],
        cmd2 => [encode_batch_payload(batch2.each_with_object({}) { |p, h| h[p] = "# #{p}\n" }), "", true]
      })

      cache = RubyLspProxy::ContainerFileCache.new(container_id: container_id, cache_dir: cache_dir, runner: runner)
      result = cache.fetch_many(paths)

      assert_equal total, result.size
      assert_equal 2, runner.captures.size
      assert File.file?(result[paths.last])
    end
  end

  def test_fetch_script_wire_format_and_skips_directories_and_missing_files
    Dir.mktmpdir do |dir|
      existing = File.join(dir, "sample.rb")
      subdir = File.join(dir, "subdir")
      missing = File.join(dir, "missing.rb")
      File.binwrite(existing, "puts 'こんにちは'\n\x00\xFF".b)
      Dir.mkdir(subdir)

      stdout, stderr, status = Open3.capture3(
        RbConfig.ruby, "-e", RubyLspProxy::ContainerFileCache::FETCH_SCRIPT, "--",
        existing, subdir, missing
      )
      assert status.success?, "FETCH_SCRIPT failed: #{stderr}"

      container_id = "c0ffee123456"
      cache_dir = File.join(dir, "cache")
      cmd = ["docker", "exec", container_id, "ruby", "-e", RubyLspProxy::ContainerFileCache::FETCH_SCRIPT, "--", existing, subdir, missing]
      runner = FakeRunner.new(captures: { cmd => [stdout, "", true] })

      cache = RubyLspProxy::ContainerFileCache.new(container_id: container_id, cache_dir: cache_dir, runner: runner)
      result = cache.fetch_many([existing, subdir, missing])

      assert_equal [existing], result.keys
      assert_equal File.binread(existing), File.binread(result[existing])
    end
  end

  def test_host_cache_write_error_logs_and_does_not_abort
    Dir.mktmpdir do |dir|
      cache_dir = File.join(dir, "cache")
      log_path = File.join(dir, "proxy.log")
      logger = RubyLspProxy::Logger.new(log_path)
      container_id = "badwrite1234"
      blocked_path = "/blocked/file.rb"
      ok_path = "/ok/file.rb"

      # Place a regular file where the parent directory for blocked_path would be created.
      blocked_parent = File.join(cache_dir, container_id, "blocked")
      FileUtils.mkdir_p(File.dirname(blocked_parent))
      File.write(blocked_parent, "not a directory")

      cmd = ["docker", "exec", container_id, "ruby", "-e", RubyLspProxy::ContainerFileCache::FETCH_SCRIPT, "--", blocked_path, ok_path]
      payload = encode_batch_payload(blocked_path => "bad\n", ok_path => "good\n")
      runner = FakeRunner.new(captures: { cmd => [payload, "", true] })

      cache = RubyLspProxy::ContainerFileCache.new(container_id: container_id, cache_dir: cache_dir, runner: runner, logger: logger)
      result = cache.fetch_many([blocked_path, ok_path])

      assert_nil result[blocked_path]
      assert_equal "good\n", File.read(result[ok_path])
      assert_includes File.read(log_path), "Cache write failed"
    end
  end

  def test_negative_caching_for_missing_files_but_not_on_exec_failure
    Dir.mktmpdir do |cache_dir|
      missing_path = "/usr/local/bundle/missing.rb"
      container_id = "1122334455667788"
      cmd = ["docker", "exec", container_id, "ruby", "-e", RubyLspProxy::ContainerFileCache::FETCH_SCRIPT, "--", missing_path]

      calls = 0
      runner = FakeRunner.new(captures: {
        cmd => lambda { |_, _|
          calls += 1
          calls == 1 ? ["", "daemon error", false] : ["", "", true]
        }
      })

      cache = RubyLspProxy::ContainerFileCache.new(container_id: container_id, cache_dir: cache_dir, runner: runner)
      assert_nil cache.fetch(missing_path)
      assert_equal 1, calls

      assert_nil cache.fetch(missing_path)
      assert_equal 2, calls

      assert_nil cache.fetch(missing_path)
      assert_equal 2, calls
    end
  end

  def test_rejects_path_traversal_and_relative_paths
    Dir.mktmpdir do |cache_dir|
      cache = RubyLspProxy::ContainerFileCache.new(container_id: "c1", cache_dir: cache_dir, runner: FakeRunner.new)
      assert_nil cache.local_path_for("relative/path.rb")
      assert_nil cache.local_path_for("/")
      dest = cache.local_path_for("/../../etc/passwd")
      assert_equal File.join(cache.container_cache_root, "etc/passwd"), dest
    end
  end
end
