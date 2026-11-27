# frozen_string_literal: true

require_relative "lib/ruby_lsp_proxy/version"

Gem::Specification.new do |spec|
  spec.name = "ruby-lsp-proxy"
  spec.version = RubyLspProxy::VERSION
  spec.authors = ["yasuhiroki"]
  spec.email = ["yasuhiroki.duck@gmail.com"]

  spec.summary = "Transparent stdio LSP proxy for running ruby-lsp inside Docker containers"
  spec.description = "Auto-detects ruby-lsp in Docker Compose, Docker, or local environments, rewrites multi-mount file URIs bidirectionally, and caches container gem/stdlib files on demand for editor navigation."
  spec.homepage = "https://github.com/yasuhiroki/ruby-lsp-proxy"
  spec.license = "MIT"
  spec.required_ruby_version = ">= 3.3.0"

  spec.metadata["source_code_uri"] = spec.homepage

  spec.files = Dir.glob("{lib,exe}/**/*").select { |f| File.file?(f) } +
               %w[README.md LICENSE.txt].select { |f| File.file?(f) }
  spec.bindir = "exe"
  spec.executables = ["ruby-lsp-proxy"]
  spec.require_paths = ["lib"]
end
