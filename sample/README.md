# `ruby-lsp-proxy` Sample Projects

This directory contains self-contained sample projects for every detection mode supported by `ruby-lsp-proxy`:

| Directory | Expected `--detect` `mode` | Container / Runtime setup |
|---|---|---|
| [`docker-compose-bundle/`](./docker-compose-bundle) | `docker-compose-bundle` | `compose.yaml` + `ruby-lsp` in `Gemfile` |
| [`docker-compose/`](./docker-compose) | `docker-compose` | `compose.yaml` + global `gem install ruby-lsp` (not in `Gemfile`) |
| [`docker-exec-bundle/`](./docker-exec-bundle) | `docker-exec-bundle` | Running `docker run` container + `ruby-lsp` in `Gemfile` |
| [`docker-exec/`](./docker-exec) | `docker-exec` | Running `docker run` container + global `gem install ruby-lsp` |
| [`local-bundle/`](./local-bundle) | `local-bundle` | Local `Gemfile` with `ruby-lsp` (no container) |
| [`local/`](./local) | `local` | Local `ruby-lsp` in `PATH` (no `Gemfile`, no container) |

## Quick Verification

### 1. Compose samples (`docker-compose-bundle` / `docker-compose`)

```sh
cd sample/docker-compose-bundle   # or sample/docker-compose
docker compose up -d --build
ruby-lsp-proxy --detect "$PWD"
```

When finished:

```sh
docker compose down
```

### 2. Standalone Docker samples (`docker-exec-bundle` / `docker-exec`)

See the `README.md` inside each directory for the exact `docker build`, `docker run`, `--detect`, and `docker stop` commands.

### 3. Local samples (`local-bundle` / `local`)

See the `README.md` inside each directory. Note that `local-bundle` and `local` do not use Docker; ensure no running Docker container bind-mounts a parent directory (or test in an isolated directory) if you want to verify local fallback specifically.

## Testing Go-to-Definition & Debug Logging

In `app.rb` of the bundler-based samples:
- `Item` jumps to `item.rb` (host bind-mount URI rewriting)
- `Sinatra::Base` jumps to the `sinatra` gem inside the container (on-demand read-only cache)
- `JSON` jumps to Ruby stdlib inside the container (on-demand read-only cache)

To inspect proxy rewriting and cache fetch logs, launch `ruby-lsp-proxy` with `--debug` (writes to `$XDG_CACHE_HOME/ruby-lsp-proxy/debug.log` or `~/.cache/ruby-lsp-proxy/debug.log`, or set `RLP_DEBUG_LOG`).
