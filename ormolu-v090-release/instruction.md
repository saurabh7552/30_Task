`/workspace/repo` is the ormolu Haskell source formatter at 0.8.1.0. We need release 0.9.0.0. `/workspace/spec/RELEASE-NOTES.md` is the changelog and that is all the specification there is; the repository's own `CHANGELOG.md`, `DESIGN.md` and documentation describe 0.8.1.0.

The notes say what changed, not how. Where they are silent, behave the way the rest of ormolu does: its formatting style, its handling of comments and Haddocks, the guarantee that formatting never changes the AST and is idempotent, and its option semantics apply to the new code.

Notes:

- Build and test with `cabal build --offline --project-file=cabal.project.verify --enable-tests all` and `cabal test --offline --project-file=cabal.project.verify ormolu:test:tests` (create `cabal.project.verify` from `cabal.project` by dropping the extra package: `packages: .`, `index-state: 2026-02-17T00:12:25Z`, `tests: True`, `allow-newer: *:template-haskell, *:base`). GHC 9.12 and every Hackage dependency are cached and there is no network. The parser library is `ghc-lib-parser` 9.14.
- Update or remove existing tests that contradict the new behaviour. We replace `tests/`, `data/` and the `test-suite tests` stanza of `ormolu.cabal` with our own copy when we check your work, so tests you add are for your own use. One test is one formatting example `data/examples/<path>.hs`: the formatted output must equal the expected `-out.hs` file and formatting the output again must change nothing. A library that does not build scores 0.
- Keep `/workspace/repo` a plain source tree: no compiled programs (`dist-newstyle` is rebuilt), nothing over 1 MiB.
- Behaviour the notes do not mention must keep working; we check the whole existing set of examples as well as the new behaviour.
