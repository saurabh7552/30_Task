`/workspace/repo` is the zod monorepo at v4.5.1. We need the 4.6 line (as released at v4.6.7). `/workspace/spec/RELEASE-NOTES.md` is the changelog and that is all the specification there is; the repository's own docs still describe 4.5.

The notes say what changed, not how. Where they are silent, behave the way the rest of the library does: its conventions for error messages, issue shapes, JSON Schema output, Classic/Mini parity and locale handling apply to the new code. A few names that our test code imports from internal modules are listed in `/workspace/spec/INTERFACE-NOTES.md`; use exactly those names.

Notes:

- Run the existing tests from the repository root with `pnpm vitest run --project zod --typecheck.enabled=false`. Dependencies are installed and there is no network.
- Update or remove existing tests that contradict the new behaviour. We replace every test file under `packages/zod/src` with our own copy when we check your work, so tests you add are for your own use.
- Do not edit package versions, lockfiles or build outputs; keep `/workspace/repo` a plain source tree with no binaries and nothing over 1 MiB.
- Behaviour the notes do not mention must keep working; we check the whole existing suite as well as the new behaviour.
