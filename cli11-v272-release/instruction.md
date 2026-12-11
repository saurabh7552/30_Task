`/workspace/repo` is the CLI11 command line parser at v2.6.1. We need the 2.7 line (as released at v2.7.2). `/workspace/spec/RELEASE-NOTES.md` is the changelog and `/workspace/spec/INTERFACE-NOTES.md` lists the names our test code uses; together they are all the specification there is. The repository's own documentation (`README.md`, `CHANGELOG.md`, `book/`) still describes 2.6.

The notes say what changed, not how. Where they are silent, behave the way the rest of CLI11 does: its conventions for error types and messages, help and config output, and the option and subcommand API apply to the new code.

Notes:

- Build and run the tests with `cmake -S . -B build -G Ninja -DCLI11_BUILD_TESTS=ON -DCLI11_BUILD_EXAMPLES=OFF && cmake --build build && ctest --test-dir build`. The toolchain and Catch2 are installed and there is no network.
- Update or remove existing tests that contradict the new behaviour. We replace `tests/` with our own copy when we check your work, so tests you add are for your own use. A test case of ours that does not compile against your headers is skipped and counts as failed, so keep public names and signatures exactly as the notes describe.
- Keep `/workspace/repo` a plain source tree: no compiled programs (the `build` directory is rebuilt), nothing over 1 MiB.
- Behaviour the notes do not mention must keep working; we check the whole existing suite as well as the new behaviour.
