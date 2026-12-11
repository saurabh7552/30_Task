# jq-v182-release: jqlang/jq at jq-1.7.1 as the agent source and a terse 1.8 changelog as the specification.
# Build tools, oniguruma and the host utilities the test suite uses are installed; offline at run time.
FROM debian:bookworm
ENV DEBIAN_FRONTEND=noninteractive LANG=C.UTF-8
RUN apt-get update -qq && apt-get install -y -qq build-essential autoconf automake libtool bison flex libonig-dev \
      python3 git valgrind patch >/dev/null 2>&1
WORKDIR /workspace/repo
COPY repo/ /workspace/repo/
# the oniguruma sources a git checkout would have in its submodule directory (the build links the system library)
RUN git clone -q --depth 1 --branch v6.9.9 https://github.com/kkos/oniguruma.git /tmp/onig && rm -rf /tmp/onig/.git && \
    mkdir -p vendor && cp -r /tmp/onig vendor/oniguruma && rm -rf modules/oniguruma && cp -r /tmp/onig modules/oniguruma && rm -rf /tmp/onig
COPY spec/ /workspace/spec/
RUN git init -q -b main && git add -A && \
    git -c user.name=j -c user.email=j@localhost commit -qm "jq 1.7.1 (branch point)" && git gc -q
