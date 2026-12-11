FROM rust:1.98.1-bookworm

ENV DEBIAN_FRONTEND=noninteractive \
    CARGO_TERM_COLOR=never \
    CARGO_INCREMENTAL=0 \
    CARGO_BUILD_JOBS=2 \
    CARGO_PROFILE_DEV_DEBUG=0 \
    CARGO_PROFILE_TEST_DEBUG=0

RUN apt-get update \
 && apt-get install -y --no-install-recommends python3 curl git patch procps ca-certificates \
 && rm -rf /var/lib/apt/lists/*

# cookcli at 4983af0ba1fb34a3b1233204498cec8e7fa5e7ee (git archive, no history)
COPY repo/ /workspace/
WORKDIR /workspace

# The web UI's compiled CSS/JS bundle is gitignored and built with npm upstream;
# it is only embedded into the binary, so empty placeholders are enough here.
RUN mkdir -p static/css static/js \
 && : > static/css/output.css \
 && : > static/js/editor.bundle.js

# Every dependency (incl. dev-dependencies) is fetched and compiled at build
# time; the run itself is offline.
RUN cargo fetch --locked \
 && cargo build --offline --bin cook \
 && cargo test --offline --no-run \
 && rm -rf target/debug/incremental

ENV CARGO_NET_OFFLINE=true

# Fresh single-commit history: no upstream commits are reachable.
RUN git init -q -b main \
 && git -c user.name=ops -c user.email=ops@example.invalid add -A \
 && git -c user.name=ops -c user.email=ops@example.invalid commit -q -m "cookcli (deployed revision)"
