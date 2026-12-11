# cli11-v272-release: CLIUtils/CLI11 at v2.6.1 as the agent source and a terse 2.7 changelog as the specification.
# Compiler toolchain, CMake and the test dependencies are installed; offline at run time.
FROM debian:bookworm
ENV DEBIAN_FRONTEND=noninteractive LANG=C.UTF-8
RUN apt-get update -qq && apt-get install -y -qq build-essential cmake ninja-build python3 git patch libboost-dev libboost-system-dev \
      catch2 >/dev/null 2>&1
# CLI11's tests download a catch.hpp at configure time when no system Catch2 exists; pre-seed CMake's find_package with Catch2 v2.13.10
RUN apt-get install -y -qq curl ca-certificates >/dev/null 2>&1 && \
    mkdir -p /opt/catch2/include/catch2 && \
    curl -sSL https://github.com/philsquared/Catch/releases/download/v2.13.10/catch.hpp -o /opt/catch2/include/catch2/catch.hpp && \
    echo "3725c0f0a75f376a5005dde31ead0feb8f7da7507644c201b814443de8355170  /opt/catch2/include/catch2/catch.hpp" | sha256sum -c -
WORKDIR /workspace/repo
COPY repo/ /workspace/repo/
COPY spec/ /workspace/spec/
RUN git init -q -b main && git add -A && \
    git -c user.name=c -c user.email=c@localhost commit -qm "CLI11 v2.6.1 (branch point)" && git gc -q
