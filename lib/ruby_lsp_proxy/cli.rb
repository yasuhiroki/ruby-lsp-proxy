# frozen_string_literal: true

require "json"
require "optparse"

module RubyLspProxy
  class CLI
    def self.run(argv, env: ENV, stdin: STDIN, stdout: STDOUT, stderr: STDERR)
      options, remaining = parse_options(argv, stdout, stderr)
      return options if options.is_a?(Integer)

      root = remaining.first || Dir.pwd
      config = Config.new(root, env: env, debug: options[:debug])
      logger = Logger.new(config.debug_log_path)
      runner = CommandRunner.new(env: env)
      target = Detector.new(local_root: config.local_root, runner: runner).detect

      if target.nil?
        stderr.puts("ruby-lsp-proxy: could not find a runnable ruby-lsp in docker compose, docker, bundle, or PATH (root: #{config.local_root})")
        return 1
      end

      if options[:detect_only]
        stdout.puts(JSON.pretty_generate(target))
        return 0
      end

      run_target(target, config, runner, logger, stdin, stdout)
    end

    def self.parse_options(argv, stdout, stderr)
      options = { detect_only: false, debug: false }
      show_version = false
      show_help = false

      parser = OptionParser.new do |opts|
        opts.banner = "Usage: ruby-lsp-proxy [OPTIONS] [PROJECT_DIR]"
        opts.separator ""
        opts.separator "Options:"
        opts.on("--debug", "Enable debug logging (writes to RLP_DEBUG_LOG or <cache_dir>/debug.log)") { options[:debug] = true }
        opts.on("--detect", "--dry-run", "Detect target ruby-lsp environment and print JSON") { options[:detect_only] = true }
        opts.on("-v", "--version", "Print version and exit") { show_version = true }
        opts.on("-h", "--help", "Show this help message and exit") { show_help = true }
        opts.separator ""
        opts.separator "Environment:"
        opts.separator "  RLP_DEBUG_LOG   Override log file path when --debug is enabled"
      end

      remaining = parser.parse(argv)
      if show_version
        stdout.puts("ruby-lsp-proxy #{RubyLspProxy::VERSION}")
        return 0
      end
      if show_help
        stdout.print(parser.help)
        return 0
      end

      [options, remaining]
    rescue OptionParser::ParseError => e
      stderr.puts("ruby-lsp-proxy: #{e.message}")
      1
    end

    def self.build_proxy_components(target, config, runner, logger)
      cache = if target[:container_id]
                ContainerFileCache.new(
                  container_id: target[:container_id],
                  cache_dir: config.cache_dir,
                  runner: runner,
                  logger: logger
                )
              end

      mapper = PathMapper.new(
        local_root: target[:local_root],
        remote_root: target[:remote_root],
        mounts: target[:mounts],
        cache: cache
      )

      [cache, mapper]
    end

    def self.run_target(target, config, runner, logger, stdin, stdout)
      cache, mapper = build_proxy_components(target, config, runner, logger)

      logger.log(
        "Detected mode=#{target[:mode]} cmd=#{target[:cmd].inspect} " \
        "local_root=#{target[:local_root]} remote_root=#{target[:remote_root]} " \
        "mounts=#{mapper.mounts.inspect} cache_root=#{cache&.container_cache_root.inspect}"
      )

      unless mapper.needs_proxy?
        Dir.chdir(target[:local_root])
        Kernel.exec(*target[:cmd])
      end

      rewriter = MessageRewriter.new(mapper, logger: logger)
      ProxySession.new(
        cmd: target[:cmd],
        local_root: target[:local_root],
        rewriter: rewriter,
        logger: logger,
        input: stdin,
        output: stdout
      ).run
    end

    private_class_method :parse_options, :build_proxy_components, :run_target
  end
end
