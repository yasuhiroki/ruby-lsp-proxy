# frozen_string_literal: true

module RubyLspProxy
  module LspIO
    module_function

    def read_exact(io, length)
      buf = +"".b
      while buf.bytesize < length
        chunk = io.read(length - buf.bytesize)
        return nil if chunk.nil? || chunk.empty?

        buf << chunk
      end
      buf
    end

    def read_message(io)
      headers = []
      while (line = io.gets("\n"))
        break if line == "\r\n" || line == "\n"

        headers << line
      end
      return nil if headers.empty? && line.nil?

      content_length = nil
      headers.each do |raw_header|
        header = raw_header.encode("ASCII", invalid: :replace, undef: :replace).strip
        next unless header.include?(":")

        name, value = header.split(":", 2)
        if name.strip.casecmp("content-length").zero?
          content_length = Integer(value.strip, 10)
          break
        end
      end
      return nil if content_length.nil? || content_length < 0

      read_exact(io, content_length)
    rescue ArgumentError
      nil
    end

    def write_message(io, body_bytes)
      body = body_bytes.b
      header = "Content-Length: #{body.bytesize}\r\n\r\n".b
      io.write(header + body)
      io.flush
    end
  end
end
