`/workspace/repo` is the zigimg image library at the release made for Zig 0.16.0. We need the release made for Zig 0.17.0. `/workspace/spec/RELEASE-NOTES.md` is the release list and `/workspace/spec/INTERFACE-NOTES.md` lists names and behaviours our test code uses; together they are all the specification there is. The repository's own documentation still describes the old release.

The library must build and pass its tests with the installed Zig 0.17.0 (`zig`, the default on `PATH`). Most of the work is moving the code to the Zig 0.17 standard library and language; the compiler's error messages and the standard library source under `/opt/zig-0.17.0/lib/std` are the reference. Where the notes are silent about image behaviour, follow the format specifications and the way the library already decodes and encodes each format.

Notes:

- Build and run the tests from `/workspace/repo` with `zig build test_build_only && ./zig-out/bin/zigimgtest` (the binary prints one line per test). The test fixtures are in `/workspace/test-suite`. There is no network.
- Update or remove existing tests that contradict the new behaviour. We replace `tests/` and the `test { ... }` block of `zigimg.zig` with our own copy when we check your work, so tests you add are for your own use. A test of ours that does not compile against your code is skipped and counts as failed, but if the library itself does not compile with Zig 0.17.0 nothing runs and the result is 0.
- Keep `/workspace/repo` a plain source tree: no compiled programs (`zig-out` and `.zig-cache` are rebuilt), nothing over 1 MiB.
- Behaviour the notes do not mention must keep working; we check the whole existing suite as well as the new behaviour.
