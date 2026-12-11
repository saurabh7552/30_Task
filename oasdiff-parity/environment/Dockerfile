# oasdiff-parity: oasdiff/oasdiff at 322d7ae8 (v1.33.0, 2026-09-17) as the agent's source,
# plus the deployed "hotfix" binary built from 3c1bb05f (2026-10-08) in a separate stage.
# Offline at run time.

# ---- reference binary: the newer revision, built here, source discarded ----
FROM golang:1.27.1 AS reference
ENV GOTOOLCHAIN=local CGO_ENABLED=0 GOFLAGS=-buildvcs=false
COPY repo/ /src/
COPY reference.patch /tmp/reference.patch
WORKDIR /src
RUN git apply /tmp/reference.patch && \
    go build -trimpath -ldflags "-s -w" -o /out/oasdiff . && \
    /out/oasdiff changelog --help >/dev/null

# ---- agent image ----
FROM golang:1.27.1
ENV GOTOOLCHAIN=local CGO_ENABLED=0 GOFLAGS=-buildvcs=false
COPY repo/ /workspace/repo/
WORKDIR /workspace/repo
# Fetch every module (incl. test-only deps) and warm the build cache so the
# offline run can build and test immediately.
RUN go mod download all && go build ./... && \
    go test -count=1 -run '^$' ./... >/dev/null && \
    go build -o /tmp/oasdiff-warm . && rm -f /tmp/oasdiff-warm
COPY --from=reference /out/oasdiff /opt/reference/oasdiff
RUN chmod 755 /opt/reference/oasdiff && \
    git init -q -b main && git add -A && \
    git -c user.name=oasdiff -c user.email=oasdiff@localhost commit -qm "oasdiff v1.33.0 (branch point of the deployed build)" && git gc -q
# No network at run time: never try to reach the module proxy.
ENV GOPROXY=off
