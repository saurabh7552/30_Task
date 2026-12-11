# posthorn-v2-hard: craigmccaskill/posthorn at v1.0.0 (2026-05-25) as the agent source, the 1.1/1.2/2.0 release notes as the only specification.
# Go module cache holds the v2.0 dependencies. Offline at run time.
FROM golang:1.25-bookworm
ENV GOTOOLCHAIN=local CGO_ENABLED=0 GOFLAGS=-buildvcs=false
# Module cache for the dependencies the v2.0 code needs (pure-Go SQLite driver and friends), plus a warm build cache.
COPY v2mod/ /tmp/v2mod/
RUN cd /tmp/v2mod && go mod download && \
    printf 'package main\nimport (_ "modernc.org/sqlite"; _ "database/sql")\nfunc main(){}\n' > main.go && \
    go build -o /dev/null . && rm -rf /tmp/v2mod
COPY repo/ /workspace/repo/
COPY spec/ /workspace/spec/
WORKDIR /workspace/repo/core
RUN go mod download && go build ./... && go test -count=1 -run '^$' ./... >/dev/null
WORKDIR /workspace/repo
RUN apt-get update && apt-get install -y --no-install-recommends git ca-certificates && rm -rf /var/lib/apt/lists/* && \
    git init -q -b main && git add -A && \
    git -c user.name=posthorn -c user.email=posthorn@localhost commit -qm "posthorn v1.0.0 (branch point)" && git gc -q
ENV GOPROXY=off
