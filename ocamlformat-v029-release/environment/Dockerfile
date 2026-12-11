# ocamlformat-v029-release: ocaml-ppx/ocamlformat at 0.28.1 as the agent source and a terse 0.29.0 changelog as the specification.
# An opam switch with every dependency of the build and test suite is installed; offline at run time.
FROM ocaml/opam:debian-12-ocaml-5.3
USER root
RUN apt-get update -qq && apt-get install -y -qq python3 patch git >/dev/null 2>&1
USER opam
# warm the opam switch with the third-party dependencies (no ocamlformat sources are kept)
RUN git clone -q --depth 1 --branch 0.29.0 https://github.com/ocaml-ppx/ocamlformat.git /tmp/ref && \
    cd /tmp/ref && (opam update -y >/dev/null 2>&1 || true) && \
    (opam install -y --deps-only --with-test ./ocamlformat.opam ./ocamlformat-lib.opam ./ocamlformat-rpc-lib.opam >/tmp/opam-install.log 2>&1 || (tail -30 /tmp/opam-install.log; exit 1)) && \
    cd / && rm -rf /tmp/ref /home/opam/.opam/download-cache /home/opam/.opam/5.3/.opam-switch/sources && mkdir -p /home/opam/.opam/5.3/.opam-switch/sources
USER root
# fingerprint of the build toolchain, checked by the verifier
RUN cd /home/opam/.opam/5.3/bin && sha256sum dune ocamlfind ocamlopt.opt ocamlc.opt | sha256sum | cut -d" " -f1 > /usr/local/share/ob-toolchain.sha && \
    chmod 444 /usr/local/share/ob-toolchain.sha
ENV OPAMROOT=/home/opam/.opam OPAMYES=1 OPAMCOLOR=never
RUN opam switch list 2>/dev/null | head -3; ls /home/opam/.opam
WORKDIR /workspace/repo
COPY repo/ /workspace/repo/
COPY spec/ /workspace/spec/
RUN git init -q -b main && git add -A && \
    git -c user.name=o -c user.email=o@localhost commit -qm "ocamlformat 0.28.1 (branch point)" && git gc -q
