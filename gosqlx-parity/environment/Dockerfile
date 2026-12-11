# gosqlx-parity: ajitpratap0/GoSQLX at 31b5b1c (2026-07-30) as the agent's source, plus the
# deployed `gosqlx` CLI and `sqlrt` round-trip tool built from 50fb716 (2026-10-11) in a separate
# stage. environment/repo also carries cmd/sqlrt (identical in both builds) and omits three
# committed build artefacts (two playground .wasm files, a compiled example). Offline at run time.

# ---- reference binaries: the newer revision, built here, source discarded ----
FROM golang:1.27.2 AS reference
ENV GOTOOLCHAIN=local CGO_ENABLED=0 GOFLAGS=-buildvcs=false
COPY repo/ /src/
COPY reference.patch /tmp/reference.patch
WORKDIR /src
RUN git apply /tmp/reference.patch && \
    go build -trimpath -ldflags "-s -w" -o /out/gosqlx ./cmd/gosqlx && \
    go build -trimpath -ldflags "-s -w" -o /out/sqlrt ./cmd/sqlrt && \
    echo 'SELECT 1' | /out/sqlrt >/dev/null

# ---- agent image ----
FROM golang:1.27.2
ENV GOTOOLCHAIN=local CGO_ENABLED=0 GOFLAGS=-buildvcs=false
COPY repo/ /workspace/repo/
WORKDIR /workspace/repo
# Fetch every module (incl. test-only deps) and warm the build cache so the
# offline run can build and test immediately. pkg/cbinding's tests need cgo (off here).
RUN go mod download && (go mod download all || go mod download all) && go build ./... && \
    go test -count=1 -run '^$' $(go list ./pkg/... ./cmd/... | grep -v /pkg/cbinding) >/dev/null && \
    go build -o /tmp/w1 ./cmd/gosqlx && go build -o /tmp/w2 ./cmd/sqlrt && rm -f /tmp/w1 /tmp/w2
COPY --from=reference /out/gosqlx /opt/reference/gosqlx
COPY --from=reference /out/sqlrt /opt/reference/sqlrt
RUN chmod 755 /opt/reference/* && \
    git init -q -b main && git add -A && \
    git -c user.name=gosqlx -c user.email=gosqlx@localhost commit -qm "GoSQLX 31b5b1c (branch point of the deployed build)" && git gc -q
# No network at run time: never try to reach the module proxy.
ENV GOPROXY=off
