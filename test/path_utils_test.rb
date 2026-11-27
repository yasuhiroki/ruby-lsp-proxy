# frozen_string_literal: true

require_relative "test_helper"

class PathUtilsTest < Minitest::Test
  def test_normalize_path
    assert_equal "/", RubyLspProxy::PathUtils.normalize_path("/")
    assert_equal "/", RubyLspProxy::PathUtils.normalize_path("///")
    assert_equal "/Users/dev/app", RubyLspProxy::PathUtils.normalize_path("/Users/dev/app/")
    assert_equal "/Users/dev/app", RubyLspProxy::PathUtils.normalize_path("/Users/dev/sub/../app///")
  end

  def test_normalize_host_mount_source
    assert_equal "/Users/dev/app", RubyLspProxy::PathUtils.normalize_host_mount_source("/host_mnt/Users/dev/app")
    assert_equal "/", RubyLspProxy::PathUtils.normalize_host_mount_source("/host_mnt")
    assert_equal "/Users/dev/app", RubyLspProxy::PathUtils.normalize_host_mount_source("/Users/dev/app")
  end

  def test_uri_encode_and_decode_round_trip
    path = "/Users/yasu/my project/日本語.rb"
    uri = RubyLspProxy::PathUtils.path_to_uri(path)
    assert_equal "file:///Users/yasu/my%20project/%E6%97%A5%E6%9C%AC%E8%AA%9E.rb", uri
    assert_equal path, RubyLspProxy::PathUtils.decode_uri_path("#{uri}#L10")
    assert_equal path, RubyLspProxy::PathUtils.decode_uri_path("#{uri}?foo=bar")
  end

  def test_decode_uri_path_handles_authorities_and_non_file_schemes
    assert_equal "/app/app.rb", RubyLspProxy::PathUtils.decode_uri_path("file://localhost/app/app.rb")
    assert_nil RubyLspProxy::PathUtils.decode_uri_path("file://otherhost/app/app.rb")
    assert_nil RubyLspProxy::PathUtils.decode_uri_path("https://example.com/app.rb")
    assert_nil RubyLspProxy::PathUtils.decode_uri_path("/app/app.rb")
  end

  def test_replace_prefix_respects_boundaries
    assert_equal "/workspace", RubyLspProxy::PathUtils.replace_prefix("/app", "/app", "/workspace")
    assert_equal "/workspace/app.rb", RubyLspProxy::PathUtils.replace_prefix("/app/app.rb", "/app", "/workspace")
    assert_equal "/app-api/app.rb", RubyLspProxy::PathUtils.replace_prefix("/app-api/app.rb", "/app", "/workspace")
    assert_equal "file:///workspace?q=1", RubyLspProxy::PathUtils.replace_prefix("file:///app?q=1", "file:///app", "file:///workspace")
    assert_equal "file:///workspace#L5", RubyLspProxy::PathUtils.replace_prefix("file:///app#L5", "file:///app", "file:///workspace")
    assert_equal "/cache/id/usr/lib/ruby.rb", RubyLspProxy::PathUtils.replace_prefix("/usr/lib/ruby.rb", "/", "/cache/id")
    assert_equal "/app.rb", RubyLspProxy::PathUtils.replace_prefix("/app/app.rb", "/app", "/")
  end

  def test_extract_bind_mounts_and_resolve_remote_from_mounts
    mounts = [
      { "Type" => "volume", "Source" => "bundle_vol", "Destination" => "/usr/local/bundle" },
      { "Type" => "bind", "Source" => "/host_mnt/Users/dev/workspace", "Destination" => "/ws" },
      { "Type" => "bind", "Source" => "/Users/dev/workspace/my_app", "Destination" => "/app" },
      { "Type" => "bind", "Source" => "/Users/dev/workspace/my_app", "Destination" => "/app" }
    ]

    extracted = RubyLspProxy::PathUtils.extract_bind_mounts(mounts)
    assert_equal [
      { local: "/Users/dev/workspace", remote: "/ws" },
      { local: "/Users/dev/workspace/my_app", remote: "/app" }
    ], extracted

    assert_equal "/app", RubyLspProxy::PathUtils.resolve_remote_from_mounts(mounts, "/Users/dev/workspace/my_app")
    assert_equal "/ws/subproj", RubyLspProxy::PathUtils.resolve_remote_from_mounts(mounts, "/Users/dev/workspace/subproj")
  end
end
