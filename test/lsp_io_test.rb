# frozen_string_literal: true

require_relative "test_helper"

class LspIOTest < Minitest::Test
  def test_round_trip_ascii_and_multibyte_messages
    payload = '{"jsonrpc":"2.0","method":"window/logMessage","params":{"message":"こんにちは 🚀"}}'.b
    pipe = StringIO.new(+"".b)
    RubyLspProxy::LspIO.write_message(pipe, payload)
    pipe.rewind

    read_back = RubyLspProxy::LspIO.read_message(pipe)
    assert_equal payload, read_back
    assert_nil RubyLspProxy::LspIO.read_message(pipe)
  end

  def test_returns_nil_for_missing_or_invalid_content_length
    assert_nil RubyLspProxy::LspIO.read_message(StringIO.new("X-Other: 1\r\n\r\n{}"))
    assert_nil RubyLspProxy::LspIO.read_message(StringIO.new("Content-Length: abc\r\n\r\n{}"))
    assert_nil RubyLspProxy::LspIO.read_message(StringIO.new("Content-Length: 10\r\n\r\nshort"))
  end
end
