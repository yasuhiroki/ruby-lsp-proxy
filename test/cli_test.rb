# frozen_string_literal: true

require_relative "test_helper"

class CLITest < Minitest::Test
  def test_version_help_and_invalid_option
    out = StringIO.new
    err = StringIO.new
    assert_equal 0, RubyLspProxy::CLI.run(["--version"], stdout: out, stderr: err)
    assert_equal "ruby-lsp-proxy #{RubyLspProxy::VERSION}\n", out.string
    assert_equal "", err.string

    help_out = StringIO.new
    assert_equal 0, RubyLspProxy::CLI.run(["--help"], stdout: help_out, stderr: err)
    assert_includes help_out.string, "Usage: ruby-lsp-proxy"
    assert_includes help_out.string, "--debug"
    assert_includes help_out.string, "RLP_DEBUG_LOG"

    bad_out = StringIO.new
    bad_err = StringIO.new
    assert_equal 1, RubyLspProxy::CLI.run(["--unknown"], stdout: bad_out, stderr: bad_err)
    assert_includes bad_err.string, "invalid option"
  end

  def test_detect_returns_1_when_no_runtime_found
    Dir.mktmpdir do |dir|
      out = StringIO.new
      err = StringIO.new
      status = RubyLspProxy::CLI.run(["--detect", dir], env: { "PATH" => "" }, stdout: out, stderr: err)
      assert_equal 1, status
      assert_includes err.string, "could not find a runnable ruby-lsp"
    end
  end

  def test_detect_returns_0_with_valid_json_and_debug_writes_log_into_missing_parent_dir
    Dir.mktmpdir do |dir|
      bin_dir = File.join(dir, "bin")
      Dir.mkdir(bin_dir)
      fake_lsp = File.join(bin_dir, "ruby-lsp")
      File.write(fake_lsp, "#!/bin/sh\necho 'ruby-lsp 0.0.0'\n")
      File.chmod(0o755, fake_lsp)

      nested_log = File.join(dir, "nested", "dir", "proxy.log")
      logger = RubyLspProxy::Logger.new(nested_log)
      logger.log("hello")
      assert_equal "hello\n", File.read(nested_log)

      out = StringIO.new
      err = StringIO.new
      status = RubyLspProxy::CLI.run(["--detect", "--debug", dir], env: { "PATH" => bin_dir }, stdout: out, stderr: err)
      assert_equal 0, status
      parsed = JSON.parse(out.string)
      assert_equal "local", parsed["mode"]
      assert_equal ["ruby-lsp"], parsed["cmd"]
    end
  end
end
