# frozen_string_literal: true

require_relative "test_helper"

class MessageRewriterTest < Minitest::Test
  include TestHelpers

  def test_batch_prefetches_unmapped_gem_uris_once_and_skips_skip_value_keys
    Dir.mktmpdir do |cache_dir|
      gem_a = "/usr/local/bundle/gems/a-1.0/lib/a.rb"
      gem_b = "/usr/local/lib/ruby/3.4.0/set.rb"
      container_id = "cafebabe0001"
      cmd = ["docker", "exec", container_id, "ruby", "-e", RubyLspProxy::ContainerFileCache::FETCH_SCRIPT, "--", gem_a, gem_b]
      payload = encode_batch_payload(gem_a => "module A; end\n", gem_b => "class Set; end\n")
      runner = FakeRunner.new(captures: { cmd => [payload, "", true] })
      cache = RubyLspProxy::ContainerFileCache.new(container_id: container_id, cache_dir: cache_dir, runner: runner)

      mapper = RubyLspProxy::PathMapper.new(
        local_root: "/Users/dev/app",
        remote_root: "/app",
        cache: cache
      )
      rewriter = RubyLspProxy::MessageRewriter.new(mapper)

      # 1. window/logMessage must NOT trigger cache fetch or rewrite message text
      log_msg = JSON.generate({
        jsonrpc: "2.0",
        method: "window/logMessage",
        params: { type: 4, message: "Indexed file:///usr/local/bundle/ignored.rb and file:///app/app.rb" }
      }).b
      rewritten_log = JSON.parse(rewriter.rewrite_server_to_client(log_msg))
      assert_equal "Indexed file:///usr/local/bundle/ignored.rb and file:///app/app.rb", rewritten_log.dig("params", "message")
      assert_equal 0, runner.captures.size

      # 2. Definition response with app file + 2 gem/stdlib files triggers ONE batched capture
      def_msg = JSON.generate({
        jsonrpc: "2.0",
        id: 10,
        result: [
          { uri: "file:///app/item.rb" },
          { uri: "file://#{gem_a}" },
          { uri: "file://#{gem_b}" }
        ]
      }).b
      rewritten_def = JSON.parse(rewriter.rewrite_server_to_client(def_msg))
      assert_equal 1, runner.captures.size
      assert_equal [
        "file:///Users/dev/app/item.rb",
        "file://#{cache.local_path_for(gem_a)}",
        "file://#{cache.local_path_for(gem_b)}"
      ], rewritten_def["result"].map { |item| item["uri"] }

      # 3. C->S hover inside cached gem file maps back to container gem path, plus workspaceEdit keys & rootPath
      c2s_msg = JSON.generate({
        jsonrpc: "2.0",
        id: 11,
        params: {
          rootPath: "/Users/dev/app",
          textDocument: { uri: "file://#{cache.local_path_for(gem_a)}" },
          changes: {
            "file:///Users/dev/app/app.rb" => [{ newText: "file:///Users/dev/app/keep_in_text" }]
          }
        }
      }).b
      rewritten_c2s = JSON.parse(rewriter.rewrite_client_to_server(c2s_msg))
      assert_equal "/app", rewritten_c2s.dig("params", "rootPath")
      assert_equal "file://#{gem_a}", rewritten_c2s.dig("params", "textDocument", "uri")
      assert_equal "file:///Users/dev/app/keep_in_text", rewritten_c2s.dig("params", "changes", "file:///app/app.rb", 0, "newText")
    end
  end

  def test_invalid_json_passes_through_unchanged
    mapper = RubyLspProxy::PathMapper.new(local_root: "/a", remote_root: "/b")
    rewriter = RubyLspProxy::MessageRewriter.new(mapper)
    raw = "{not json".b
    assert_equal raw, rewriter.rewrite_client_to_server(raw)
    assert_equal raw, rewriter.rewrite_server_to_client(raw)
  end
end
