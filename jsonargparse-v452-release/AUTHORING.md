# jsonargparse-v452-release: authoring notes

Style: **SWE-EVO release evolution** (pilot slot 3). Base = tag `v4.51.0` (2026-08-20), target = tag `v4.52.0`
(2026-09-01). The agent gets the base repo and the 4.52.0 changelog section as the only specification; the
hidden tests are the upstream 4.52.0 test suite.

## Provenance

- Repository: https://github.com/mauvilsa/jsonargparse (MIT), Python.
- Release window: 41 files changed, +6,611/-1,640; package sources 17 files, about +1,650 lines (new
  `_completions_jsonschema.py`, large edits to `_typehints.py`, `_common.py`, `_signatures.py`, ...).
- `solution/solve.sh` = `git diff v4.51.0 v4.52.0 -- jsonargparse` (package only).
- `environment/spec/RELEASE-NOTES.md` = CHANGELOG section 4.52.0 verbatim. `INTERFACE-NOTES.md` lists the six
  private names the tests import (below).

## The 4.52.0 content (from the notes)

Import-path allow/deny lists in `set_parsing_settings` (stdlib code-execution paths denied by default);
`--*.help` and known subclasses for class types nested in containers; experimental `jsonschema` completion
type; callable protocols accepted by compatible functions; `fail_untyped="all"`; `NamedTuple`, `NewType`,
`LiteralString`, `ReadOnly` TypedDict keys; fixes for `Callable` with class return types, instance factory
protocols, postponed `Literal`, sets of class types, completions of nested class types, stub-file return types,
unsubscripted typing aliases, `Hashable` / `Sized`, and more.

## How the hidden tests were chosen

1. Ran the v4.51.0 tests on v4.51.0 (1,998 pass) and the v4.52.0 tests on v4.52.0 (2,324 pass, 3 environment
   failures: two shell-completion-after-space cases and an fsspec zip case, excluded).
2. A test is **F2P** when it is new or its function source (with decorators) changed between the tags and it passes
   on 4.52.0; **P2P** when unchanged and it passes on both (`pilot/jap_sets.py`). 343 F2P candidates, 1,981 P2P.
3. Excluded from grading: `test_completions_jsonschema.py` (94 F2P tests, exact schema assertions; the
   notes call the format experimental and subject to change).
4. Graded F2P: 249 tests in five features: ImportPaths 79, TypeHints 102 (typehints, typing, postponed
   annotations, stubs resolver), Subclasses 45 (subclasses, dataclasses, link arguments, namespace, paths),
   Signatures 17 (signatures, deprecated), Completions 6 (shtab).

Scoring (`tests/run_tests.py`): reward = mean of per-feature F2P pass fractions x (P2P tests still passing /
P2P total). `all_pass` = every F2P and P2P test passes. The hidden `jsonargparse_tests` directory replaces the
agent's before pytest runs (`--continue-on-collection-errors`, so a module that cannot import only loses its
own tests).

## Interface contract (why INTERFACE-NOTES.md exists)

The new tests import six names from private modules that do not exist in 4.51.0: `_common.ImportDenied`,
`_common.check_import_path`, `_common.get_settings_logger`, `_typehints.Untyped`, `_typehints.ReadOnly`,
`_optionals.LiteralString`. Without them whole test modules fail at import whatever the agent builds, so the brief
lists them with their semantics, taken from the 4.52.0 docstrings. Messages and behaviours beyond that are
unspecified; tests that match on message text (for example `match="'subprocess'"` for `ImportDenied`) are a
known source of spec gaps: check `failure_messages.json` of real runs.

## Validation (Docker, python:3.12, image `jap-v452-dev`)

| tree | F2P | P2P | reward |
|---|---|---|---|
| base v4.51.0 (no-op) | 17 / 249 | 1,163 / 1,981 | 0.058 |
| oracle (`solution/solve.sh`) | 249 / 249 | 1,981 / 1,981 | 1.000 |
| `controls/no_import_paths.py` (oracle with the import-path policy never denying) | 185 / 249 (ImportPaths 0.27, Signatures 0.65) | 1,981 / 1,981 | 0.783 |

No-op P2P is below 100% because modules that import the new names lose all their tests, P2P included.

Not yet done: Harbor oracle / no-op, GPT-6.1 attempts, contamination probe.

## Risks

- **Test brittleness.** Upstream tests assert exact help text, error messages and log lines. Expect shared
  failures across attempts that are spec gaps; classify them before judging the model.
- **Private-API coupling.** Beyond the six listed names, tests may use other private helpers that already exist at
  base; a design that changes them breaks tests (acceptable: the brief says to follow the library's conventions).
- **Contamination.** v4.52.0 was released 2026-09-01; PyPI packages and docs are public. The image has the test
  dependencies but not jsonargparse (checked at build), and `depsrc` is not shipped.
- **Windows checkout.** The hidden tests directory lacks the upstream `LICENSE.rst` symlink; no test needs it
  (oracle passes 100%).
