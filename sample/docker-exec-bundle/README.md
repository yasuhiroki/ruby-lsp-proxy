# `docker-exec-bundle` sample

Expected `ruby-lsp-proxy --detect` mode: `docker-exec-bundle`

## Setup & Verify

```sh
cd sample/docker-exec-bundle
docker build -t rlp-sample-docker-exec-bundle .
docker run -d --rm --name rlp-sample-docker-exec-bundle -v "$PWD:/app" -w /app rlp-sample-docker-exec-bundle
ruby-lsp-proxy --detect "$PWD"
```

## Cleanup

```sh
docker stop rlp-sample-docker-exec-bundle
```
