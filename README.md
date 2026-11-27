# ruby-lsp-proxy

A zero-dependency stdio proxy for running `ruby-lsp` inside Docker / Docker Compose containers while keeping editor features (diagnostics, go-to-definition, hover, completion) working transparently on the host.

## Features

- **Auto-detection**: Probes running `docker compose` services, running `docker` containers with a bind mount matching the project root, local `bundle exec ruby-lsp`, and `ruby-lsp` in `PATH`.
- **Multi-mount URI rewriting**: Rewrites `file://` URIs and `rootPath` across all Docker bind mounts using longest-prefix matching.
- **On-demand gem & stdlib caching**: When the container `ruby-lsp` returns locations outside host bind mounts (such as `/usr/local/bundle/gems/...` or `/usr/local/lib/ruby/...`), `ruby-lsp-proxy` fetches them in a single batched `docker exec` call into a read-only (`0444`) host cache scoped by container ID. Subsequent jumps or hover requests inside those cached files are reverse-mapped back to their container paths automatically.

## Installation

```sh
gem build ruby-lsp-proxy.gemspec
gem install ./ruby-lsp-proxy-*.gem
```

## Usage

```sh
ruby-lsp-proxy [OPTIONS] [PROJECT_DIR]
```

Options:

- `--debug`: Enable debug logging
- `--detect`, `--dry-run`: Detect target `ruby-lsp` environment and print JSON
- `-v`, `--version`: Print version and exit
- `-h`, `--help`: Show help and exit

### `vim-lsp` example

```vim
au User lsp_setup call lsp#register_server({
      \ 'name': 'ruby-lsp-proxy',
      \ 'cmd': {server_info->['ruby-lsp-proxy', lsp#utils#find_nearest_parent_file_directory(lsp#utils#get_buffer_path(), 'Gemfile')]},
      \ 'allowlist': ['ruby'],
      \ })
```

## Environment Variables

- `RLP_DEBUG_LOG`: Optional log file path used when `--debug` is enabled (defaults to `$XDG_CACHE_HOME/ruby-lsp-proxy/debug.log` or `~/.cache/ruby-lsp-proxy/debug.log`).
