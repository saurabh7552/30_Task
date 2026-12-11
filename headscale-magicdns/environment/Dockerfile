# headscale-magicdns: juanfont/headscale v0.23.0 (2024-09-18) as the agent's source, plus a stripped
# reference binary built from v0.26.1 (2025-06-06) in a separate stage. Offline at run time.

# ---- reference binary: the later release, built here, source discarded ----
FROM golang:1.27.2 AS reference
ENV GOTOOLCHAIN=local CGO_ENABLED=0 GOFLAGS=-buildvcs=false
COPY repo/ /src/
COPY reference.patch /tmp/reference.patch
WORKDIR /src
RUN git init -q . && git apply /tmp/reference.patch && \
    go build ./... && \
    go build -trimpath -ldflags "-s -w" -o /out/headscale ./cmd/headscale && \
    /out/headscale version >/dev/null

# ---- observation tool for the agent and the verifier ----
FROM golang:1.27.2 AS probe
ENV GOTOOLCHAIN=local CGO_ENABLED=0 GOFLAGS=-buildvcs=false
COPY probe/ /probe/
WORKDIR /probe
RUN go build -trimpath -ldflags "-s -w" -o /out/dnsprobe .

# ---- agent image ----
FROM golang:1.27.2
ENV GOTOOLCHAIN=local CGO_ENABLED=0 GOFLAGS=-buildvcs=false
# Modules the later release needs (so that an implementation may use them offline), then the checkout's own.
COPY --from=reference /go/pkg/mod /go/pkg/mod
COPY repo/ /workspace/repo/
WORKDIR /workspace/repo
# Fetch every module the checkout builds and tests with, and warm the build cache, so the offline run can build
# and test immediately.
RUN go build ./... && go test -count=1 -run '^$' ./... >/dev/null && \
    go build -o /tmp/hs-warm ./cmd/headscale && rm -f /tmp/hs-warm
COPY --from=reference /out/headscale /opt/reference/headscale
COPY --from=probe /out/dnsprobe /opt/probe/dnsprobe
COPY probe/README.txt probe/main.go /opt/probe/
RUN chmod 755 /opt/reference/headscale /opt/probe/dnsprobe && \
    git init -q -b main && git add -A && \
    git -c user.name=headscale -c user.email=headscale@localhost commit -qm "headscale v0.23.0 (branch point of the deployed build)" && git gc -q
# No network at run time: never try to reach the module proxy.
ENV GOPROXY=off
