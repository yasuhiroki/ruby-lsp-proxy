# frozen_string_literal: true

require_relative "test_helper"

class ProxySessionTest < Minitest::Test
  def test_bidirectional_piped_session_rewrites_uris_and_content_length
    Dir.mktmpdir do |dir|
      lib_dir = File.expand_path("../lib", __dir__)
      server_script = <<~RUBY
        $LOAD_PATH.unshift(#{lib_dir.inspect})
        require "json"
        require "ruby_lsp_proxy/lsp_io"
        STDIN.binmode
        STDOUT.binmode
        STDOUT.sync = true
        while (body = RubyLspProxy::LspIO.read_message(STDIN))
          req = JSON.parse(body)
          resp = JSON.generate({
            jsonrpc: "2.0",
            id: req["id"],
            echoed_uri: req.dig("params", "textDocument", "uri")
          }).b
          RubyLspProxy::LspIO.write_message(STDOUT, resp)
        end
      RUBY

      mapper = RubyLspProxy::PathMapper.new(local_root: dir, remote_root: "/app")
      rewriter = RubyLspProxy::MessageRewriter.new(mapper)

      client_read, client_write = IO.pipe
      server_read, server_write = IO.pipe

      session = RubyLspProxy::ProxySession.new(
        cmd: [RbConfig.ruby, "-e", server_script],
        local_root: dir,
        rewriter: rewriter,
        input: client_read,
        output: server_write
      )

      t = Thread.new { session.run }

      request = JSON.generate({
        jsonrpc: "2.0",
        id: 1,
        method: "textDocument/definition",
        params: { textDocument: { uri: "file://#{dir}/app.rb" } }
      }).b
      RubyLspProxy::LspIO.write_message(client_write, request)
      client_write.close

      response_body = RubyLspProxy::LspIO.read_message(server_read)
      server_read.close
      exit_code = t.value
      client_read.close unless client_read.closed?
      server_write.close unless server_write.closed?

      assert_equal 0, exit_code
      parsed = JSON.parse(response_body)
      assert_equal "file://#{dir}/app.rb", parsed["echoed_uri"]
    end
  end

  def test_early_child_exit_completes_without_hanging_when_input_remains_open
    Dir.mktmpdir do |dir|
      mapper = RubyLspProxy::PathMapper.new(local_root: dir, remote_root: "/app")
      rewriter = RubyLspProxy::MessageRewriter.new(mapper)

      client_read, client_write = IO.pipe
      server_read, server_write = IO.pipe

      session = RubyLspProxy::ProxySession.new(
        cmd: [RbConfig.ruby, "-e", "exit 0"],
        local_root: dir,
        rewriter: rewriter,
        input: client_read,
        output: server_write
      )

      t = Thread.new { session.run }
      assert t.join(2), "ProxySession#run should exit promptly after child exits"
      assert_equal 0, t.value
    ensure
      [client_read, client_write, server_read, server_write].each do |io|
        io.close if io && !io.closed?
      end
    end
  end

  def test_sigterm_with_active_logger_forwards_signal_without_trap_context_error
    Dir.mktmpdir do |dir|
      lib_dir = File.expand_path("../lib", __dir__)
      server_script = <<~RUBY
        $LOAD_PATH.unshift(#{lib_dir.inspect})
        require "ruby_lsp_proxy/lsp_io"
        Signal.trap("TERM") { exit 0 }
        STDOUT.binmode
        STDOUT.sync = true
        RubyLspProxy::LspIO.write_message(STDOUT, '{"ready":true}'.b)
        sleep 5
      RUBY

      log_path = File.join(dir, "proxy.log")
      logger = RubyLspProxy::Logger.new(log_path)
      mapper = RubyLspProxy::PathMapper.new(local_root: dir, remote_root: "/app")
      rewriter = RubyLspProxy::MessageRewriter.new(mapper, logger: logger)

      client_read, client_write = IO.pipe
      server_read, server_write = IO.pipe

      session = RubyLspProxy::ProxySession.new(
        cmd: [RbConfig.ruby, "-e", server_script],
        local_root: dir,
        rewriter: rewriter,
        logger: logger,
        input: client_read,
        output: server_write
      )

      t = Thread.new { session.run }
      ready_msg = RubyLspProxy::LspIO.read_message(server_read)
      assert_equal '{"ready":true}'.b, ready_msg

      Process.kill("TERM", Process.pid)
      assert t.join(2), "ProxySession#run should exit promptly after forwarding SIGTERM"
      assert_equal 0, t.value
    ensure
      [client_read, client_write, server_read, server_write].each do |io|
        io.close if io && !io.closed?
      end
    end
  end
end
