# frozen_string_literal: true

require "open3"

module RubyLspProxy
  class ProxySession
    def initialize(cmd:, local_root:, rewriter:, logger: nil, input: STDIN, output: STDOUT)
      @cmd = cmd
      @local_root = local_root
      @rewriter = rewriter
      @logger = logger
      @input = input
      @output = output
    end

    def run
      @input.binmode
      @output.binmode
      @output.sync = true

      child_in, child_out, wait_thr = Open3.popen2(*@cmd, chdir: @local_root)
      child_in.binmode
      child_in.sync = true
      child_out.binmode

      previous_traps = install_signal_traps(wait_thr.pid)

      t_in = Thread.new do
        forward_stream(from: @input, to: child_in, label: "C->S", close_on_exit: child_in) do |body|
          @rewriter.rewrite_client_to_server(body)
        end
      end

      t_out = Thread.new do
        forward_stream(from: child_out, to: @output, label: "S->C", close_on_exit: child_out) do |body|
          @rewriter.rewrite_server_to_client(body)
        end
      end

      t_out.join
      close_stream_safely(child_in)
      close_stream_safely(child_out)
      unless t_in.join(0.1)
        t_in.kill
        t_in.join(0.1)
      end

      status = wait_thr.value
      status.exitstatus || 0
    ensure
      close_stream_safely(child_in)
      close_stream_safely(child_out)
      restore_signal_traps(previous_traps) if previous_traps
    end

    private

    def install_signal_traps(child_pid)
      previous = {}
      %w[TERM INT].each do |sig|
        previous[sig] = Signal.trap(sig) do
          # CRITICAL: Never call @logger or acquire any Mutex inside Signal.trap (raises ThreadError).
          Process.kill("TERM", child_pid)
        rescue Errno::ESRCH
          nil
        end
      end
      previous
    rescue ArgumentError
      nil
    end

    def restore_signal_traps(previous)
      previous.each do |sig, handler|
        Signal.trap(sig, handler || "DEFAULT")
      end
    rescue ArgumentError
      nil
    end

    def forward_stream(from:, to:, label:, close_on_exit:)
      while (body = LspIO.read_message(from))
        rewritten = yield(body)
        @logger&.log("#{label}: #{rewritten.dup.force_encoding('UTF-8')[0, 300]}")
        LspIO.write_message(to, rewritten)
      end
    rescue IOError, SystemCallError
      nil
    ensure
      close_stream_safely(close_on_exit)
    end

    def close_stream_safely(stream)
      return if stream.nil? || stream.closed?

      stream.close
    rescue IOError, SystemCallError
      nil
    end
  end
end
