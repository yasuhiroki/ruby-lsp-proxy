# `docker-exec` sample

Expected `ruby-lsp-proxy --detect` mode: `docker-exec`

## Setup & Verify

```sh
cd sample/docker-exec
docker build -t rlp-sample-docker-exec .
docker run -d --rm --name rlp-sample-docker-exec -v "$PWD:/app" -w /app rlp-sample-docker-exec
ruby-lsp-proxy --detect "$PWD"
```

## Cleanup

```sh
docker stop rlp-sample-docker-exec
```
