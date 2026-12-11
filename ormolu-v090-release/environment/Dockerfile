# ormolu-v090-release: tweag/ormolu at 0.8.1.0 as the agent source and a terse 0.9.0.0 changelog as the specification.
# GHC, cabal and every Hackage dependency of the 0.9.0.0 build and test suite (ghc-lib-parser 9.14) are installed;
# offline at run time.
FROM haskell:9.12
ENV LANG=C.UTF-8 DEBIAN_FRONTEND=noninteractive
RUN apt-get update -qq && apt-get install -y -qq python3 git patch >/dev/null 2>&1
# warm the cabal store with the third-party dependencies for the target build (no ormolu sources are kept)
RUN git clone -q --depth 1 --branch 0.9.0.0 https://github.com/tweag/ormolu.git /tmp/ref && \
    cd /tmp/ref && cabal update >/dev/null 2>&1; \
    cd /tmp/ref && printf 'packages: .\nindex-state: 2026-02-17T00:12:25Z\ntests: True\nallow-newer:\n    *:template-haskell,\n    *:base,\n' > cabal.project.warm && \
    cabal build --project-file=cabal.project.warm --only-dependencies --enable-tests all 2>&1 | tail -3; \
    rm -rf /tmp/ref
WORKDIR /workspace/repo
COPY repo/ /workspace/repo/
COPY spec/ /workspace/spec/
RUN git init -q -b main && git add -A && \
    git -c user.name=h -c user.email=h@localhost commit -qm "ormolu 0.8.1.0 (branch point)" && git gc -q
