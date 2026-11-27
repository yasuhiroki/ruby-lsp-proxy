# frozen_string_literal: true

module RubyLspProxy
  class Config
    def initialize(local_root, env: ENV, debug: false)
      @local_root = PathUtils.normalize_path(local_root)
      @env = env
      @debug = !!debug
    end

    attr_reader :local_root

    def debug?
      @debug
    end

    def cache_dir
      xdg_cache = @env["XDG_CACHE_HOME"].to_s.strip
      base = xdg_cache.empty? ? File.expand_path("~/.cache") : xdg_cache
      PathUtils.normalize_path(File.join(base, "ruby-lsp-proxy"))
    end

    def debug_log_path
      return nil unless debug?

      explicit = @env["RLP_DEBUG_LOG"].to_s.strip
      return PathUtils.normalize_path(explicit) unless explicit.empty?

      File.join(cache_dir, "debug.log")
    end
  end
end
