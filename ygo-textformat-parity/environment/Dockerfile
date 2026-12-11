# ygo-textformat-parity: reearth/ygo at 3f207e38 (2026-10-08) as the agent's source,
# with Yjs 13.6.30 (the library ygo is meant to match) installed outside the repo.
# Offline at run time.
FROM golang:1.24-bookworm
ENV GOTOOLCHAIN=local CGO_ENABLED=0 GOFLAGS=-buildvcs=false DEBIAN_FRONTEND=noninteractive
RUN apt-get update && apt-get install -y --no-install-recommends nodejs npm git ca-certificates && rm -rf /var/lib/apt/lists/*
# Yjs reference (the versions the repo's testutil already pins), outside the workspace.
COPY repo/testutil/package.json repo/testutil/package-lock.json /opt/ygo-node/
RUN cd /opt/ygo-node && npm ci --ignore-scripts && npm cache clean --force
ENV NODE_PATH=/opt/ygo-node/node_modules
COPY repo/ /workspace/repo/
WORKDIR /workspace/repo
# Warm the module and build caches so the offline run can build and test immediately.
RUN go mod download all && go build ./... && go test -count=1 -run '^$' ./... >/dev/null
RUN git init -q -b main && git add -A && \
    git -c user.name=ygo -c user.email=ygo@localhost commit -qm "ygo 3f207e38 (branch point)" && git gc -q
ENV GOPROXY=off
