# frozen_string_literal: true

require "fileutils"

module RubyLspProxy
  class Logger
    def initialize(path)
      @path = path.nil? || path.empty? ? nil : path
      @mutex = Mutex.new
    end

    def enabled?
      !@path.nil?
    end

    def log(message)
      return unless @path

      @mutex.synchronize do
        FileUtils.mkdir_p(File.dirname(@path))
        File.open(@path, "a", encoding: "UTF-8") do |fh|
          fh.puts(message.to_s.chomp)
        end
      end
    rescue SystemCallError
      nil
    end
  end
end
