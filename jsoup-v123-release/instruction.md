`/workspace/repo` is the jsoup HTML parser library at 1.21.2. We need the 1.23 line (as released at 1.23.2). `/workspace/spec/RELEASE-NOTES.md` is the changelog and that is all the specification there is; the repository's own documentation (`README.md`, `CHANGES.md`) still describes 1.21.

The notes say what changed, not how. Where they are silent, behave the way the rest of the library does: its conventions for exceptions and `Validate` messages, parse-error reporting, source ranges, cleaning, selectors, and the `Connection` API apply to the new code.

Notes:

- Run the existing tests from the repository root with `mvn -o -B test`. Dependencies are cached and there is no network; do not change `pom.xml`. We build with our own copy of `pom.xml`, so build configuration changes do not carry over.
- Update or remove existing tests that contradict the new behaviour. We replace `src/test` with our own copy when we check your work, so tests you add are for your own use. A test file of ours that does not compile against your code is skipped and its tests count as failed, so keep public API names and signatures exactly as the notes describe.
- Keep `/workspace/repo` a plain source tree: no compiled programs, nothing over 1 MiB.
- Behaviour the notes do not mention must keep working; we check the whole existing suite as well as the new behaviour.
