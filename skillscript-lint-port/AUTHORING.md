# skillscript-lint-port: authoring notes

## Provenance

- Repository: https://github.com/sshwarts/skillscript (MIT, © 2026 Scott Shwarts). It holds a runtime, compiler, linter and CLI for Skillscript, a small declarative language for agent workflows. About 75 stars; the repo was created 2026-05-20.
- Snapshot: `4d73b65ea3005d617e13f19c58761bf90c647228` (2026-08-31, release 0.40.1). `environment/skillscript/` contains `src/`, `tests/`, `docs/`, `examples/`, `scaffold/`, the package/tsconfig files, the README and the LICENSE. The image re-inits git with one snapshot commit.
- Ported component: `src/parser.ts` (2,303 lines, no imports) and `src/lint.ts` (4,275 lines, 80 rules), plus the parts of `src/secrets.ts`, `src/mutation-gate.ts`, `src/filters.ts` (`KNOWN_FILTERS`) and `src/errors.ts` that they use. That is about 6.6k lines of TypeScript including comments, roughly 3.5k lines of logic. Both files were still changing after 2026-07-01: #Tags (07-16), #Deadline (07-17), removal of `# OnError:` (07-27), connector-arg lint (07-23), unbounded-dispatch lint (07-21), append-structured advisory (07-06), store-failure handling (08-17) and the unguarded-dotted-ref rule (08-30). The repo as a whole is from May–August 2026 and very small, so it is unlikely to be memorised.
- Interface: `environment/skillscript/src/skillcheck-ref.ts` was written for this task. It calls the upstream `parse()` and async `lint()` unchanged and prints `JSON.stringify({parsed: {...parsed, targets: [...targets.values()]}, lint}, null, 2)`. The exit status is 1 when there are errors. `--options` maps a JSON file onto `LintOptions`, including a fixture `SkillStore` (`skills`, `error`) so that the store-backed rules can be reached. The Docker build bundles it with esbuild 0.24.2 into `/opt/skillscript/dist/skillcheck-ref.mjs`, which runs on Node 22.12.0 (`node:22.12.0-bookworm-slim`). Python is Debian bookworm's 3.11.

## Verifier (tests/test.sh, tests/run_corpus.py)

1. `expect`: runs the hidden copy of the bundle (`tests/reference/skillcheck-ref.mjs`, the same esbuild output) with the image's node on every case. The result is compared with the frozen outputs in `tests/expected.tar.gz`, which I generated locally with the official Node 22.12.0 darwin-arm64 build; the drift count goes to `results.json` → `reference`. The live outputs are authoritative. Without node, the frozen outputs are used.
2. Sandbox: deletes `node`, `npm`, `npx`, `corepack`, `yarn`, `skillcheck-ref`, `/usr/local/lib/node_modules` and `/opt/skillscript`. The verifier runs in a fresh container, so this only removes the image's copies.
3. `score`: statically screens every `.py` in the port for process creation, FFI, sockets, dynamic import and reference paths. It then copies the port to a temp directory and runs `python3 skillcheck.py [--options F] FILE` from an empty working directory with a minimal environment and a 30 s timeout per case. For each case, stdout bytes and the exit status are compared.
4. Reward is 1 only if all 1,964 cases match (100%). `results.json` holds per-family match counts and up to 50 mismatching case names.

Corpus (`tests/corpus.tar.gz`, 1,964 cases):

| family | n | source |
|---|---|---|
| `uptest_*` | 908 | every distinct string/template literal containing `# Skill:` in `tests/*.test.ts`, extracted with the TypeScript compiler API, so the values are cooked |
| `upex_*` | 70 | `examples/skillscripts`, `scaffold/skills`, `tests/adversarial/*` |
| `gen_*` / `genmut_*` | ~560 | grammar-based random skills (`tests/gen_corpus.py`, seed 20261012), optionally mutated |
| `upmut_*` | ~340 | mutated upstream vectors |
| `micro_*` | 85 | focused cases: `# Timeout:`/`# Deadline:` numbers, `shell(argv=…)`/`notify(connectors=…)` JSON literals, collation of target names, UTF-16 truncation at 40/60 units |

About half of the generated cases come with an `.options.json` (random connectors, allowlists, tool schemas, agents, model aliases, shell allowlist, unsafe-shell flag, call site, capabilities, fixture store with Disabled skills or `# Returns:` children, store error). Mutations include CRLF, BOM, deleted/duplicated/swapped lines, indentation shifts, tabs, Unicode whitespace (NBSP, U+2028, U+3000, U+FEFF, U+0085, U+001C, …), astral characters, quote and paren noise, and Markdown fences. The upstream families can be seen in the image under `/opt/skillscript/tests`; the generated ones are hidden. Across the corpus 75 of the 80 rules fire. `no-entry-target` is unreachable upstream, `plugin-collision` is a stub, and `unknown-tool-on-connector`/`unverified-qualified-tool` need a live registry that the CLI never passes.

## Local validation (no Docker)

`tests/test.sh` was run locally with `SANDBOX=0 NODE=<node 22.12.0>` (results below):

| port | reward | cases matched |
|---|---|---|
| skeleton | 0 | 0 / 1964 |
| oracle (`solution/solve.sh`), run 1 | 1 | 1964 / 1964 |
| oracle, run 2 | 1 | 1964 / 1964 |
| `controls/naive_js_semantics.sh` | 0 | 1730 / 1964 (88.1%) |
| `controls/python_regex_whitespace.sh` | 0 | 1900 / 1964 (96.7%) |
| `controls/icu_sort_missing.sh` | 0 | 1909 / 1964 (97.2%) |
| `controls/v8_json_errors_missing.sh` | 0 | 1905 / 1964 (97.0%) |
| `controls/lint_logic_slips.sh` | 0 | 1788 / 1964 (91.0%) |

Each JS-semantics family on its own (the oracle with one family replaced by the obvious Python idiom) causes misses: Python `re` as-is 97.4%, `str.strip/isspace` 99.2%, code-point lengths 99.0%, plain sort 97.2%, `json.loads` errors 97.0%, `int()`-based parseInt and number printing 96.6%. Object-key order (array-index keys first, `__proto__`) is emulated in the oracle but deliberately not exercised (100%), because only unusual kwarg names reach it. The oracle also matched 100% on three further generated corpora with other seeds (3 × 486 cases), and the V8 `JSON.parse` emulation matched node on 40k fuzzed strings. The oracle was run under Python 3.9 (full live-reference run) and 3.14 (frozen-expectation path), both 1964/1964. The image itself was not built here (no Docker in the authoring session), so the first image build must confirm `reference.drift_vs_frozen == 0`.

The oracle is 4.3k lines of Python (`parser.py` 1.36k, `lint.py` 2.2k, `jscompat.py`, `jsonjs.py`, `cli.py`). It was written as a line-by-line translation and needed fixes only in the JSON-error emulation, which was fuzzed against node directly.

## Why it is hard (and fair)

- Volume with exactness. Two modules with about 120 functions, 80 rules, and hundreds of message templates with exact punctuation and Unicode (`—`, `→`, `…`). Every message's key order matters (`{rule, severity, block, message}` in `secret-use-only`, unlike the others). Each rule walks a different subset of ops (top-level only vs. nested vs. else blocks) and has its own dedup keys. The agent can run the reference, so every detail can be observed, but none of it can be skipped.
- JS semantics the obvious Python idioms get wrong, all named in the instruction as part of the spec:
  - JS `\s`/`trim()` include U+FEFF and exclude U+001C–U+001F and U+0085. JS `\w`/`\d`/`\b` are ASCII-only. JS `.` excludes `\r` and U+2028/2029. JS `$` without `m` only matches at end of input. The multiline `^`/`$` in Markdown extraction also break on `\r`.
  - `.slice(0, 40|60)` and `.length > 60` work in UTF-16 units, so they can split surrogate pairs, which `JSON.stringify` then prints as `\udXXX`.
  - `parseInt` accepts `+8`, `12s`, `0x1A` → 0, rejects `١٢`/`1_000` the JS way, and rounds huge values to doubles that print as `1e+21`, `100000000000000000000`, ….
  - Finding order comes from `localeCompare`, which is ICU root collation: `_` < `-` < digits < letters, case-insensitive at the primary level, lowercase first at the tertiary level.
  - A `shell(argv=…)` with invalid JSON embeds V8's `JSON.parse` message: position, line/column, the 10-character context window with `...`, the special-string cases, and token classification (`Unexpected number`/`string`).
- None of this is trivia that cannot be found. It all follows from the TypeScript source plus the runtime. A careful porter who fuzzes against the reference, which the image offers via `skillcheck-ref`, will converge. The verifier checks only observable CLI output.

## Risks / notes

- Exactness threshold is 100%. The oracle hits 100% on this corpus and on independent corpora, so the threshold is achievable. Node version drift between the frozen expectations and the image is reported (`reference.drift_vs_frozen`), not hidden. The live reference output is used for scoring.
- The ICU collation alphabet that reaches the sort is limited to `[A-Za-z0-9_()-]` (target names are restricted to `[A-Za-z_][\w-]*`, plus `(frontmatter)`), so the comparison is fully determined.
- The static screen is a backstop. The real anti-cheat is that node and the reference are deleted before the port runs.
- Agent timeout is 5,400 s. A strong agent could plausibly port the bulk in that time; the difficulty lies in closing the last few percent.
