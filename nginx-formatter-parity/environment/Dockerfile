# nginx-formatter-parity: soulteary/nginx-formatter at v2.3.0 (9d96d990, 2026-09-01) as the agent's
# source, plus the deployed binary built from v2.6.2 (f5f80df2, 2026-10-11) in a separate stage.
# Offline at run time.

# ---- reference binary: the newer revision, built here, source discarded ----
FROM golang:1.27.2 AS reference
ENV GOTOOLCHAIN=local CGO_ENABLED=0 GOFLAGS=-buildvcs=false
COPY repo/ /src/
COPY reference.patch /tmp/reference.patch
WORKDIR /src
RUN git apply /tmp/reference.patch && \
    go build -trimpath -ldflags "-s -w" -o /out/nginx-formatter . && \
    /out/nginx-formatter version >/dev/null

# ---- agent image ----
FROM golang:1.27.2
ENV GOTOOLCHAIN=local CGO_ENABLED=0 GOFLAGS=-buildvcs=false
COPY repo/ /workspace/repo/
WORKDIR /workspace/repo
# Fetch every module (incl. test-only deps) and warm the build cache so the
# offline run can build and test immediately.
RUN go mod download all && go build ./... && \
    go test -count=1 -run '^$' ./... >/dev/null && \
    go build -o /tmp/nf-warm . && rm -f /tmp/nf-warm
COPY --from=reference /out/nginx-formatter /opt/reference/nginx-formatter
RUN chmod 755 /opt/reference/nginx-formatter && \
    git init -q -b main && git add -A && \
    git -c user.name=nginx-formatter -c user.email=nginx-formatter@localhost commit -qm "nginx-formatter v2.3.0 (branch point of the deployed build)" && git gc -q
# No network at run time: never try to reach the module proxy.
ENV GOPROXY=off
