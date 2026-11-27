# frozen_string_literal: true

require_relative "test_helper"

class ConfigTest < Minitest::Test
  def test_debug_disabled_by_default_even_if_rlp_debug_log_is_set
    cfg = RubyLspProxy::Config.new("/tmp/proj", env: { "RLP_DEBUG_LOG" => "/tmp/custom.log" })
    refute cfg.debug?
    assert_nil cfg.debug_log_path
  end

  def test_debug_log_path_defaults_to_cache_dir_and_respects_xdg_cache_home
    cfg = RubyLspProxy::Config.new("/tmp/proj", env: { "XDG_CACHE_HOME" => "/tmp/xdg" }, debug: true)
    assert cfg.debug?
    assert_equal "/tmp/xdg/ruby-lsp-proxy", cfg.cache_dir
    assert_equal "/tmp/xdg/ruby-lsp-proxy/debug.log", cfg.debug_log_path
  end

  def test_debug_log_path_uses_rlp_debug_log_when_debug_is_enabled
    cfg = RubyLspProxy::Config.new("/tmp/proj", env: { "RLP_DEBUG_LOG" => " /tmp/logs/rlp.log " }, debug: true)
    assert cfg.debug?
    assert_equal "/tmp/logs/rlp.log", cfg.debug_log_path
  end
end
