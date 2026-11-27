# frozen_string_literal: true

module RubyLspProxy
  class PathMapper
    def initialize(local_root:, remote_root:, mounts: [], cache: nil)
      @local_root = PathUtils.normalize_path(local_root)
      @remote_root = PathUtils.normalize_path(remote_root)
      @cache = cache

      mount_entries = build_mount_entries(mounts)
      @mounts = mount_entries.map { |m| { local: m[:local], remote: m[:remote] } }
      @local_to_remote_mounts = mount_entries.sort_by { |m| [-m[:local].length, m[:local] == @local_root ? 0 : 1] }
      @remote_to_local_mounts = mount_entries.sort_by { |m| [-m[:remote].length, m[:remote] == @remote_root ? 0 : 1] }
    end

    attr_reader :local_root, :remote_root, :mounts

    def cache_enabled?
      !@cache.nil?
    end

    def needs_proxy?
      cache_enabled? || @mounts.any? { |m| m[:local] != m[:remote] }
    end

    def local_to_remote_path(path)
      return path unless path.is_a?(String)

      if @cache
        remote = @cache.remote_path_for(path)
        return remote if remote
      end

      @local_to_remote_mounts.each do |mount|
        if PathUtils.match_prefix?(path, mount[:local])
          return PathUtils.replace_prefix(path, mount[:local], mount[:remote])
        end
      end

      path
    end

    def local_to_remote_uri(uri)
      return uri unless uri.is_a?(String) && uri.start_with?("file://")

      base, suffix = PathUtils.split_uri_suffix(uri)

      if @cache
        decoded = PathUtils.decode_uri_path(base)
        if decoded
          remote = @cache.remote_path_for(decoded)
          return "#{PathUtils.path_to_uri(remote)}#{suffix}" if remote
        end
      end

      @local_to_remote_mounts.each do |mount|
        mount[:local_uri_prefixes].each do |from_uri|
          next unless PathUtils.match_prefix?(base, from_uri)

          replaced = PathUtils.replace_prefix(base, from_uri, mount[:remote_uri])
          return "#{replaced}#{suffix}"
        end
      end

      uri
    end

    def remote_to_local_path(path)
      return path unless path.is_a?(String)

      @remote_to_local_mounts.each do |mount|
        if PathUtils.match_prefix?(path, mount[:remote])
          return PathUtils.replace_prefix(path, mount[:remote], mount[:local])
        end
      end

      if @cache
        cached = @cache.local_path_for(path)
        return cached if cached && File.file?(cached)
      end

      path
    end

    def remote_to_local_uri(uri)
      return uri unless uri.is_a?(String) && uri.start_with?("file://")

      base, suffix = PathUtils.split_uri_suffix(uri)

      @remote_to_local_mounts.each do |mount|
        mount[:remote_uri_prefixes].each do |from_uri|
          next unless PathUtils.match_prefix?(base, from_uri)

          replaced = PathUtils.replace_prefix(base, from_uri, mount[:local_uri])
          return "#{replaced}#{suffix}"
        end
      end

      if @cache
        remote_path = PathUtils.decode_uri_path(base)
        if remote_path
          cached = @cache.fetch(remote_path)
          return "#{PathUtils.path_to_uri(cached)}#{suffix}" if cached
        end
      end

      uri
    end

    def uncached_remote_path(uri)
      return nil unless cache_enabled? && uri.is_a?(String) && uri.start_with?("file://")

      base, = PathUtils.split_uri_suffix(uri)
      mapped = @remote_to_local_mounts.any? do |mount|
        mount[:remote_uri_prefixes].any? { |from_uri| PathUtils.match_prefix?(base, from_uri) }
      end
      return nil if mapped

      PathUtils.decode_uri_path(base)
    end

    def prefetch_remote_paths(paths)
      return {} unless @cache && !paths.empty?

      @cache.fetch_many(paths)
    end

    private

    def build_mount_entries(raw_mounts)
      seen_local = {}
      entries = []

      add_entry = lambda do |local, remote|
        return if seen_local[local]

        seen_local[local] = true
        entries << {
          local: local,
          remote: remote,
          local_uri: PathUtils.path_to_uri(local),
          local_uri_prefixes: PathUtils.make_uri_prefixes(local),
          remote_uri: PathUtils.path_to_uri(remote),
          remote_uri_prefixes: PathUtils.make_uri_prefixes(remote)
        }
      end

      add_entry.call(@local_root, @remote_root)

      Array(raw_mounts).each do |mount|
        local = PathUtils.normalize_path(mount[:local] || mount["local"])
        remote = PathUtils.normalize_path(mount[:remote] || mount["remote"])
        add_entry.call(local, remote)
      end

      entries
    end
  end
end
