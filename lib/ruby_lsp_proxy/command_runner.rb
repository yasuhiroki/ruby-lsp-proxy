# frozen_string_literal: true

require "open3"

module RubyLspProxy
  class CommandRunner
    def initialize(env: ENV)
      @env = env
    end

    def command_exists?(name)
      path_env = @env["PATH"].to_s
      return false if path_env.empty?

      path_env.split(File::PATH_SEPARATOR).any? do |dir|
        next false if dir.empty?

        candidate = File.join(dir, name)
        File.file?(candidate) && File.executable?(candidate)
      end
    end

    def capture(cmd, chdir: nil)
      opts = chdir ? { chdir: chdir } : {}
      stdout, stderr, status = Open3.capture3(*cmd, **opts)
      [stdout, stderr, status.success?]
    rescue Errno::ENOENT, SystemCallError
      ["", "", false]
    end

    def probe(cmd, chdir: nil)
      _stdout, _stderr, ok = capture(cmd, chdir: chdir)
      ok
    end
  end
end
