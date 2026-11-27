# frozen_string_literal: true

require_relative "test_helper"

class PathMapperTest < Minitest::Test
  include TestHelpers

  def test_multi_mount_longest_prefix_and_needs_proxy
    mounts = [
      { local: "/Users/dev/mono", remote: "/mono" },
      { local: "/Users/dev/mono/gems/shared", remote: "/shared_gem" }
    ]
    mapper = RubyLspProxy::PathMapper.new(
      local_root: "/Users/dev/mono/app",
      remote_root: "/app",
      mounts: mounts
    )

    assert mapper.needs_proxy?
    assert_equal "file:///app/app.rb", mapper.local_to_remote_uri("file:///Users/dev/mono/app/app.rb")
    assert_equal "file:///shared_gem/lib/shared.rb#L3", mapper.local_to_remote_uri("file:///Users/dev/mono/gems/shared/lib/shared.rb#L3")
    assert_equal "file:///mono/other.rb", mapper.local_to_remote_uri("file:///Users/dev/mono/other.rb")

    assert_equal "file:///Users/dev/mono/app/app.rb", mapper.remote_to_local_uri("file:///app/app.rb")
    assert_equal "file:///Users/dev/mono/gems/shared/lib/shared.rb", mapper.remote_to_local_uri("file:///shared_gem/lib/shared.rb")
  end

  def test_identity_mount_with_cache_enabled_still_needs_proxy_and_does_not_cache_local_files
    Dir.mktmpdir do |cache_dir|
      gem_remote = "/usr/local/bundle/gems/thor-1.5.0/lib/thor.rb"
      container_id = "deadbeef1234"
      cmd = ["docker", "exec", container_id, "ruby", "-e", RubyLspProxy::ContainerFileCache::FETCH_SCRIPT, "--", gem_remote]
      payload = encode_batch_payload(gem_remote => "class Thor; end\n")
      runner = FakeRunner.new(captures: { cmd => [payload, "", true] })
      cache = RubyLspProxy::ContainerFileCache.new(container_id: container_id, cache_dir: cache_dir, runner: runner)

      mapper = RubyLspProxy::PathMapper.new(
        local_root: "/Users/dev/app",
        remote_root: "/Users/dev/app",
        mounts: [{ local: "/Users/dev/app", remote: "/Users/dev/app" }],
        cache: cache
      )

      assert mapper.needs_proxy?
      assert_nil mapper.uncached_remote_path("file:///Users/dev/app/main.rb")
      assert_equal "file:///Users/dev/app/main.rb", mapper.remote_to_local_uri("file:///Users/dev/app/main.rb")
      assert_equal 0, runner.captures.size

      # Unmapped gem path is fetched into cache and reverse-mapped on C->S.
      assert_equal gem_remote, mapper.uncached_remote_path("file://#{gem_remote}#L12")
      mapped_local_uri = mapper.remote_to_local_uri("file://#{gem_remote}#L12")
      expected_local = File.join(cache_dir, "deadbeef1234", "usr/local/bundle/gems/thor-1.5.0/lib/thor.rb")
      assert_equal "file://#{expected_local}#L12", mapped_local_uri
      assert_equal "file://#{gem_remote}?a=1", mapper.local_to_remote_uri("file://#{expected_local}?a=1")
    end
  end

  def test_no_proxy_needed_when_identity_mount_and_no_cache
    mapper = RubyLspProxy::PathMapper.new(local_root: "/Users/dev/app", remote_root: "/Users/dev/app")
    refute mapper.needs_proxy?
  end
end
