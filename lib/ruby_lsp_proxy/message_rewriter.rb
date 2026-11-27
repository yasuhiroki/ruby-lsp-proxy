# frozen_string_literal: true

require "json"

module RubyLspProxy
  class MessageRewriter
    # NOTE: Exclude free-form text, markdown, and log fields from both URI rewriting and cache prefetching.
    SKIP_VALUE_KEYS = %w[
      text
      newText
      insertText
      filterText
      sortText
      label
      detail
      documentation
      message
      value
    ].freeze

    def initialize(mapper, logger: nil)
      @mapper = mapper
      @logger = logger
    end

    def rewrite_client_to_server(body_bytes)
      payload = JSON.parse(body_bytes.dup.force_encoding("UTF-8"))
      rewritten = rewrite_node(payload, :c2s)
      JSON.generate(rewritten).b
    rescue JSON::ParserError, Encoding::UndefinedConversionError, Encoding::InvalidByteSequenceError => e
      @logger&.log("Skipped C->S message rewrite (#{e.class}): #{e.message}")
      body_bytes
    end

    def rewrite_server_to_client(body_bytes)
      payload = JSON.parse(body_bytes.dup.force_encoding("UTF-8"))
      if @mapper.cache_enabled?
        remote_paths = collect_remote_paths(payload)
        @mapper.prefetch_remote_paths(remote_paths) unless remote_paths.empty?
      end
      rewritten = rewrite_node(payload, :s2c)
      JSON.generate(rewritten).b
    rescue JSON::ParserError, Encoding::UndefinedConversionError, Encoding::InvalidByteSequenceError => e
      @logger&.log("Skipped S->C message rewrite (#{e.class}): #{e.message}")
      body_bytes
    end

    private

    def rewrite_uri(uri, direction)
      direction == :c2s ? @mapper.local_to_remote_uri(uri) : @mapper.remote_to_local_uri(uri)
    end

    def rewrite_path(path, direction)
      direction == :c2s ? @mapper.local_to_remote_path(path) : @mapper.remote_to_local_path(path)
    end

    def rewrite_node(node, direction)
      case node
      when Hash
        rewritten = {}
        node.each do |key, value|
          key_str = key.to_s
          new_key = key_str.start_with?("file://") ? rewrite_uri(key_str, direction) : key
          rewritten[new_key] = if SKIP_VALUE_KEYS.include?(key_str)
                               value
                             elsif key_str == "rootPath" && value.is_a?(String)
                               rewrite_path(value, direction)
                             else
                               rewrite_node(value, direction)
                             end
        end
        rewritten
      when Array
        node.map { |item| rewrite_node(item, direction) }
      when String
        node.start_with?("file://") ? rewrite_uri(node, direction) : node
      else
        node
      end
    end

    def collect_remote_paths(node, paths = [])
      case node
      when Hash
        node.each do |key, value|
          key_str = key.to_s
          if key_str.start_with?("file://")
            remote = @mapper.uncached_remote_path(key_str)
            paths << remote if remote
          end
          next if SKIP_VALUE_KEYS.include?(key_str)

          collect_remote_paths(value, paths)
        end
      when Array
        node.each { |item| collect_remote_paths(item, paths) }
      when String
        if node.start_with?("file://")
          remote = @mapper.uncached_remote_path(node)
          paths << remote if remote
        end
      end
      paths
    end
  end
end
