# frozen_string_literal: true

module RubyLspProxy
  module PathUtils
    URI_SAFE_PATTERN = %r{\A[A-Za-z0-9/:@!$&'()*+,;=.\-_~]\z}.freeze

    module_function

    def normalize_path(path)
      expanded = File.expand_path(path)
      stripped = expanded.sub(%r{/+\z}, "")
      stripped.empty? ? "/" : stripped
    end

    def normalize_host_mount_source(raw_source)
      # NOTE: Docker Desktop on macOS may expose bind mount sources under /host_mnt.
      cleaned = raw_source.to_s.sub(%r{\A/host_mnt(?=/|$)}, "")
      cleaned = "/" if cleaned.empty?
      normalize_path(cleaned)
    end

    def encode_uri_path(path)
      return "/" if path == "/"

      encoded = +""
      path.encode("UTF-8").each_byte do |byte|
        ch = byte.chr(Encoding::ASCII_8BIT)
        encoded << (ch.match?(URI_SAFE_PATTERN) ? ch : format("%%%02X", byte))
      end
      encoded
    end

    def path_to_uri(path)
      normalized = normalize_path(path)
      return "file:///" if normalized == "/"

      "file://#{encode_uri_path(normalized)}"
    end

    def split_uri_suffix(uri)
      idx = uri.index(/[?#]/)
      return [uri, ""] if idx.nil?

      [uri[0...idx], uri[idx..-1]]
    end

    def decode_uri_path(uri)
      return nil unless uri.is_a?(String) && uri.start_with?("file://")

      base, = split_uri_suffix(uri)
      raw_path = if base.start_with?("file://localhost/")
                   base.delete_prefix("file://localhost")
                 elsif base.start_with?("file:///")
                   base.delete_prefix("file://")
                 else
                   return nil
                 end

      decoded = raw_path.b.gsub(/%([0-9A-Fa-f]{2})/) { [Regexp.last_match(1)].pack("H2") }.force_encoding("UTF-8")
      return nil unless decoded.valid_encoding?

      normalize_path(decoded)
    rescue Encoding::CompatibilityError
      nil
    end

    def make_uri_prefixes(path)
      normalized = normalize_path(path)
      return ["file:///"] if normalized == "/"

      quoted = "file://#{encode_uri_path(normalized)}"
      raw = "file://#{normalized}"
      quoted == raw ? [quoted] : [quoted, raw]
    end

    def match_prefix?(value, prefix)
      return true if value == prefix
      return false unless value.start_with?(prefix)

      prefix.end_with?("/") || (value.length > prefix.length && %w[/ ? #].include?(value[prefix.length]))
    end

    def replace_prefix(value, old, new)
      return new if value == old
      return value unless value.start_with?(old)

      rest = value[old.length..-1]
      if old.end_with?("/")
        return new.end_with?("/") ? "#{new}#{rest}" : "#{new}/#{rest}"
      end

      return value unless value.length > old.length && %w[/ ? #].include?(value[old.length])

      if rest.start_with?("/") && new.end_with?("/")
        "#{new}#{rest[1..-1]}"
      else
        "#{new}#{rest}"
      end
    end

    def extract_bind_mounts(mounts)
      return [] unless mounts.is_a?(Array)

      seen = {}
      result = []
      mounts.each do |mount|
        next unless mount.is_a?(Hash) && mount["Type"] == "bind"

        raw_source = mount["Source"].to_s
        raw_dest = mount["Destination"].to_s
        next if raw_source.empty? || raw_dest.empty?

        local = normalize_host_mount_source(raw_source)
        remote = normalize_path(raw_dest)
        key = [local, remote]
        next if seen[key]

        seen[key] = true
        result << { local: local, remote: remote }
      end
      result
    end

    def resolve_remote_from_mounts(mounts, local_root)
      bind_mounts = extract_bind_mounts(mounts)
      return nil if bind_mounts.empty?

      normalized_root = normalize_path(local_root)
      best_prefix_len = -1
      best_prefix_remote = nil

      bind_mounts.each do |mount|
        source = mount[:local]
        dest = mount[:remote]
        return dest if normalized_root == source

        if source == "/"
          next if best_prefix_len >= 1

          best_prefix_len = 1
          best_prefix_remote = replace_prefix(normalized_root, "/", dest)
        elsif normalized_root.start_with?("#{source}/") && source.length > best_prefix_len
          best_prefix_len = source.length
          best_prefix_remote = replace_prefix(normalized_root, source, dest)
        end
      end

      best_prefix_remote
    end
  end
end
