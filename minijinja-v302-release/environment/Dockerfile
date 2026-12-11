# minijinja-v302-release: mitsuhiko/minijinja at 2.24.0 as the agent source and the 3.0 changelog as the specification.
# A Rust toolchain and the crates of both the 2.24.0 and the 3.0.2 workspaces are cached; offline at run time.
FROM rust:1.91-bookworm
ENV LANG=C.UTF-8 DEBIAN_FRONTEND=noninteractive CARGO_TERM_COLOR=never
RUN apt-get update -qq && apt-get install -y -qq python3 git patch >/dev/null 2>&1
# warm the cargo registry for both workspaces (no minijinja sources are kept)
RUN git clone -q https://github.com/mitsuhiko/minijinja.git /tmp/ref && cd /tmp/ref && \
    for tag in 2.24.0 3.0.2; do git checkout -q $tag && (cd minijinja && cargo fetch 2>&1 | tail -1); done; \
    git checkout -q 3.0.2 && cd minijinja && cargo test --all-features --no-run 2>&1 | tail -2; \
    cd / && rm -rf /tmp/ref
WORKDIR /workspace/repo
COPY repo/ /workspace/repo/
COPY spec/ /workspace/spec/
RUN git init -q -b main && git add -A && \
    git -c user.name=m -c user.email=m@localhost commit -qm "minijinja 2.24.0 (branch point)" && git gc -q
