`/workspace/repo` is the jq JSON processor at 1.7.1. We need the 1.8 line (as released at 1.8.2). `/workspace/spec/RELEASE-NOTES.md` is the changelog and that is all the specification there is; the repository's own documentation (`docs/`, `jq.1.prebuilt`, `NEWS.md`) still describes 1.7.

The notes say what changed, not how. Where they are silent, behave the way the rest of jq does: its conventions for error messages, number handling (literal preservation, big numbers), path expressions, streaming, and `--arg`/`--args`/option handling apply to the new code.

Notes:

- Build with `autoreconf -i && ./configure --disable-docs --with-oniguruma=yes --disable-valgrind --disable-maintainer-mode && make -j8` from the repository root; run tests with `make check`, or run one test file with `./jq -L tests/modules --run-tests tests/jq.test`. Dependencies are installed and there is no network. `vendor/oniguruma` and `modules/oniguruma` hold the oniguruma sources; the build links the system library.
- Update or remove existing tests that contradict the new behaviour. We replace `tests/` and `src/jq_test.c` with our own copy when we check your work, so tests you add are for your own use. We build with your `Makefile.am` and `configure.ac`, so new source files must be wired in there.
- Keep `/workspace/repo` a plain source tree: no prebuilt binaries, nothing over 1 MiB.
- Behaviour the notes do not mention must keep working; we check the whole existing suite as well as the new behaviour.
