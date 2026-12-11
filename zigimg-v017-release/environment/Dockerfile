# zigimg-v017-release: zigimg/zigimg at the Zig 0.16 release tag as the agent source and a terse Zig 0.17 release changelog as the specification.
# Both Zig toolchains and the image test fixtures are installed; offline at run time. `zig` is 0.17.0.
FROM debian:bookworm
ENV DEBIAN_FRONTEND=noninteractive LANG=C.UTF-8
RUN apt-get update -qq && apt-get install -y -qq curl xz-utils git python3 patch ca-certificates >/dev/null 2>&1
RUN set -e; for v in 0.16.0 0.17.0; do \
      curl -sSL https://ziglang.org/download/$v/zig-x86_64-linux-$v.tar.xz -o /tmp/zig-$v.tar.xz && \
      mkdir -p /opt/zig-$v && tar -xJf /tmp/zig-$v.tar.xz -C /opt/zig-$v --strip-components=1 && rm /tmp/zig-$v.tar.xz; \
    done; ln -s /opt/zig-0.17.0/zig /usr/local/bin/zig; zig version
# the fixture repository the test suite reads from ../test-suite
RUN git clone -q --depth 1 https://github.com/zigimg/test-suite /workspace/test-suite && rm -rf /workspace/test-suite/.git
WORKDIR /workspace/repo
COPY repo/ /workspace/repo/
COPY spec/ /workspace/spec/
RUN git init -q -b main && git add -A && \
    git -c user.name=z -c user.email=z@localhost commit -qm "zigimg zigimg_zig_0.16.0 (branch point)" && git gc -q
