# frozen_string_literal: true

$LOAD_PATH.unshift File.expand_path("../lib", __dir__)
require "ruby_lsp_proxy"
require "minitest/autorun"
require "tmpdir"
require "stringio"

module TestHelpers
  class FakeRunner
    attr_reader :captures, :probes

    def initialize(commands: [], captures: {}, probes: {})
      @commands = Array(commands)
      @capture_map = captures
      @probe_map = probes
      @captures = []
      @probes = []
    end

    def command_exists?(name)
      @commands.include?(name)
    end

    def capture(cmd, chdir: nil)
      @captures << [cmd, chdir]
      handler = @capture_map[cmd]
      if handler.respond_to?(:call)
        handler.call(cmd, chdir)
      elsif handler
        handler
      else
        ["", "", false]
      end
    end

    def probe(cmd, chdir: nil)
      @probes << [cmd, chdir]
      handler = @probe_map[cmd]
      if handler.respond_to?(:call)
        handler.call(cmd, chdir)
      else
        !handler.nil? && handler
      end
    end
  end

  def encode_batch_payload(entries)
    out = +"".b
    entries.each do |path, content|
      pb = path.b
      db = content.b
      out << "#{pb.bytesize} #{db.bytesize}\n".b
      out << pb
      out << db
    end
    out
  end
end
