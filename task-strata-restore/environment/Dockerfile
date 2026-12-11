FROM golang:1.24-bookworm

# gcc + libc headers are needed for the cgo sqlite driver; git so the agent can inspect history/diffs
RUN apt-get update && apt-get install -y --no-install-recommends git gcc libc6-dev ca-certificates \
    && rm -rf /var/lib/apt/lists/*

ENV CGO_ENABLED=1 GOTOOLCHAIN=local

# The repository ships with the task (environment/strata.tar.gz): one commit, no later history.
# All Go modules are downloaded and every package (incl. tests) is compiled here, at build time,
# so nothing needs the internet afterwards and the verifier can run with network "none".
# tests/ pins lib/pq (imported by the postgres tests) so the tidied tests/go.mod is the same on every build;
# the verifier uses its own copy of that tidied file (tests/build_mod/ in the hidden tests).
COPY strata.tar.gz /tmp/strata.tar.gz
RUN mkdir -p /workspace && tar -xzf /tmp/strata.tar.gz -C /workspace && rm /tmp/strata.tar.gz \
    && cd /workspace/strata && go mod tidy && go build ./... && go test -count=1 -run '^$' ./... >/dev/null \
    && cd tests && go mod edit -require=github.com/lib/pq@v1.12.3 && go mod tidy && go vet ./... >/dev/null && go test -count=1 -run '^$' ./... >/dev/null \
    && cd /workspace/strata && go test -race -count=1 -run '^$' ./... >/dev/null

WORKDIR /workspace/strata
