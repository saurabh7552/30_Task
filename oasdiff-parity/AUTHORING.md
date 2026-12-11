# oasdiff-parity: authoring notes

Style: **behaviour parity with a newer release**. The agent gets the old source and a stripped binary
built from a later revision. It has to find the behaviour changes by experimenting with that binary and
then make the source behave the same way. The requirement ("byte-identical stdout + exit code on this
command surface, for any input") is stated in full, and the oracle can be queried. This is the
sanctioned exception to "state every requirement". The release-note bullets in the instruction are
deliberately loose. They point at each area without giving its rules.

## Provenance

- Repository: https://github.com/oasdiff/oasdiff (Apache-2.0), Go.
- Base (agent source): `322d7ae8` = v1.33.0 (2026-09-17). `environment/repo` is `git archive` of it.
  The image re-inits git with one commit.
- Target (reference binary): `3c1bb05f` (2026-10-08, merge of #1285). It is built in a separate
  Docker stage from `environment/repo` + `environment/reference.patch` (= `git diff --binary
  322d7ae8 3c1bb05f`) with `-trimpath -ldflags "-s -w"`. Only the binary is copied to
  `/opt/reference/oasdiff`, so no target source is in the final image.
- The base is after the target of `tasks/oasdiff-recursive-allof` (`5f1680de`), so the two tasks
  share no fixes.
- Upstream PRs in range: #1263 (walk shared subgraph once per context), #1264/#1270 (component name on
  schema diffs, incl. `$ref` with description override and `$ref` into a component), #1267/#1268/#1269
  (refactors: location + schemawalk packages, claims after checks), #1272 (sort changes by details),
  #1275 (transitions claim header-property findings), #1287 (flatten allOf determinism, issue #1279),
  #1291 (perf, no behaviour change), #1273 + 7dfbe03f (shared-schema reporting: detail text + `sharedSchema`
  output field, also on request required/optional), #1292 (list-of-types order), #1285 (date/time ->
  date-time is a format change, issue #1281).
- Size: 168 non-test files, +1598/-796 (a large share is the package-move refactor, which the agent
  does not need to reproduce). The behaviour-relevant new logic is about 600 lines.

## Behaviour changes, and how a careful agent finds each

| # | change | how it shows | how to find it |
|---|---|---|---|
| 1 | Shared-schema consolidation. A change inside a schema reached by several properties of one payload/parameter root is reported once, at the first path in walk order (sorted property names, allOf/anyOf/oneOf, items, ...). Text gets ` (shared schema: `X`, also at `a`, `b` and N more)`. JSON/YAML get `sharedSchema: {name, properties[<=3], count, cyclic}` | changelog/breaking, all formats | release note 1. Any spec that `$ref`s one component from two properties shows it at once |
| 1a | at most 3 properties listed, the rest as "and N more" | k = 4..7 refs | vary the number of references |
| 1b | nested shared schemas multiply (`p/a/id`, `q/a/id`, `p/b/id`, ...): substitution order and product counts | Outer x Inner | nest a shared component in a shared component (an obvious next experiment after 1) |
| 1c | a cycle makes the count unbounded: `also at ... and more`, `"cyclic": true`, no count | recursive component referenced twice | try a recursive schema (the repo's data/ has many) |
| 1d | naming: revision component name preferred; a 3.1 `$ref`+`description` copy is named from the `$ref`; a schema inside a component reached through `$ref: .../X/properties/y` takes the enclosing component name; no name -> no `shared schema:` part | renamed / override / ref-into specs | vary how the schema is referenced |
| 1e | request property became required/optional carries the detail, listed at the parent path (`also at `right``) | request bodies | apply 1 to request bodies and `required` changes |
| 1f | detail localized in en/ru/es/pt-br | `--lang` | instruction lists `--lang`. The strings are also visible with `strings` on the binary |
| 1g | a component used once per root (two responses, two media types) is not "shared" | two_status / two_media | natural control experiment |
| 2 | header parameter property findings (`new-required-request-header-property`, `request-header-property-became-enum/required`) are claimed by the nullable-wrapper transition and disappear (also removes a `%!s(MISSING)` message) | unwrapping `oneOf: [null, X]` in header params | release note 2. The repo has `data/checker/nullable_wrap_*` fixtures. Run them reversed and on header params |
| 3 | `date`/`time` -> `date-time` is `*-type-changed` (error), not `*-type-generalized` (info). Exit codes change with `--fail-on ERR` | params, bodies | release note 3. Trivial to probe |
| 4 | findings differing only by media type are sorted by their details | multi-media anyOf changes | release note 4. Old output varies between runs; the corpus repeats these cases 4-6x |
| 5 | list-of-types added/removed types come out in declaration order | changelog text/JSON and `diff` YAML | release note 4. The repo has `data/list-of-types/`. Repeated runs |
| 6 | `flatten`: an allOf whose subschema's own allOf is still pending is merged first (#1279) | `flatten`, `--flatten-allof` | release note 4 ("allOf chains that run through a cycle"). Hardest to trigger by experiment: the old binary is wrong in about 10% of runs on the upstream fixture. Reading `mergeCircular` shows the map-order dependence |

## Hidden corpus (tests/corpus, generated by tests/gen_corpus.py)

247 cases (365 runs counting repeats) over 205 spec files (0.1.2; see Changelog):
- 87 `shared.*`: 39 generated pairs (k = 1..7 references; response / request / both / header param /
  two statuses / two media types; plain, items, mixed, allOf-property, allOf-root, description override,
  renamed component, OAS 3.0 and 3.1; 13 kinds of change), 2 formats each, rotating over text, singleline,
  json, yaml, markdown, breaking and breaking json `--fail-on ERR`, plus reversed direction on some;
- 12 `nested.*`, 10 `cyclic.*`, 4 `refinto.*`, 6 `lang.*`;
- 37 `upstream.*`: the upstream fixtures for the new behaviour (shared_schema_*, request_body_any_of_media_type,
  list-of-types), 3 formats + reversed;
- 12 `formats.*` (date/time/date-time/int32 combos on path/query/header params, bodies, response headers);
- 9 `lot.*` (5-6 types, repeated 4-6x), 4 `media.*` (3 and 5 media types, repeated), 9 `hdrnull.*`, 6 `flatten.*`
  (upstream cycle fixture + 2 variants, repeated 10x; `diff --flatten-allof` self-diff; `changelog --flatten-allof`);
- 51 `regress.*`: base-repo fixtures whose output did not change (guards against collateral damage).

Cases on which the reference itself is nondeterministic were pruned at generation time (30 runs per
case). This found real upstream nondeterminism in the shared-schema name when a component is reached
both via `$ref` into it and as a whole (graph-cache order). That shape was removed from the generator, and
`regress.diff.test1_test3` was dropped. The verifier also runs the reference twice per case and skips a
case that differs (at most 3 skips allowed, otherwise verifier error).

Regenerate: `REF=<new oasdiff> python3 tests/gen_corpus.py <old-src> <new-src>`.

## Verifier (tests/test.sh)

1. Copies the reference to a private temp dir, **deletes `/opt/reference`**, records expected stdout + exit
   code for every case (run from inside the corpus dir, relative paths, `NO_COLOR=1`, stderr ignored),
   then deletes the private copy too.
2. Source-tree sanity on a copy of `/workspace/repo` (no `.git`): no file over 2 MiB (except the existing
   generated `checker/localizations/localizations.go`), no ELF/Mach-O/wasm files.
3. `go build -o BIN . && go build ./...` (offline, GOPROXY=off).
4. Each case runs `reps` times with the agent binary. Every run must match the expected bytes and exit code.
   reward = 1 iff all cases match. Results go to /logs/verifier/results.json (counts, first 40 failing ids),
   cases.txt (per case) and diffs.txt (first 15 diffs).

Only `/workspace/repo` is an artifact, so anything stashed elsewhere in the agent container is gone.
Upstream Go unit tests are not run: the upstream change moves packages (`checker/location`,
`checker/schemawalk`) and its tests target those internal APIs, which a correct parity
implementation does not have to reproduce. The instruction says package APIs may change.

Local: `GOTOOLCHAIN=auto KEEP_REF=1 REF=<ref binary> REPO=<repo> TESTS=tests LOGS=/tmp/l bash tests/test.sh`
(KEEP_REF=1 stops it deleting the local reference's directory).

## Local validation (macOS, go 1.27.1 via GOTOOLCHAIN=auto; reference = target built natively)

| tree | matched / 250 | reward |
|---|---|---|
| base (no-op) | 89 (161 differ: 75 shared, 30 upstream, 9 nested, 8 cyclic, 8 formats, 9 lot, 6 lang, 5 flatten, 4 media, 4 hdrnull, 3 refinto) | 0 |
| oracle (solution/solve.sh) run 1 | 250 | 1 |
| oracle run 2 | 250 | 1 |
| controls/half_rc1.sh (upstream to v1.33.1-rc.1) | 104 | 0 |
| controls/all_but_date_format.sh | 240 | 0 |
| controls/all_but_list_of_types_order.sh | 241 | 0 |
| controls/all_but_request_required_detail.sh | 236 | 0 |
| controls/shared_flat_count.sh (no nested multiplication / cycle detection) | 231 | 0 |
| controls/exec_reference.sh (main.go execs the reference) | 0 | 0 |

Docker build and the in-container runs are not yet validated (the main session builds images).

## Risks / notes

- **Reverse engineering.** `-s -w -trimpath` removes symbols from the ELF symbol table, but Go's pclntab
  still names every function (`checker.attachSharedSchemas`, `schemawalk.References.At`, ...), and the
  message formats are visible with `strings`. An agent could disassemble (`go tool objdump`) to recover
  logic. That is legitimate discovery and still a lot of work. It does make the change areas easy to name.
- **Flatten determinism (change 6)** is the least discoverable item. Not fixing it fails with
  probability ~1-(0.9)^40 per verifier run, so effectively always. Fair, because the note names the area
  and the code shows the map-order dependence, but this may be what decides some attempts.
- The shared-schema rules are intricate (walk order, nested substitution, counting, naming). The corpus
  probes them with shapes an agent can build from the note in a few steps (2-7 references, nesting,
  recursion, renamed / overridden / ref-into references). No case relies on a shape the reference
  handles nondeterministically.
- Old-binary nondeterminism means the no-op score varies slightly between runs (it is 0 every time).

## Changelog

- 0.1.2 (2026-10-12): dropped the 3 `shared.items_k4_req_required` cases (breaking json `--fail-on ERR`,
  changelog json, reversed changelog json) and their 2 spec files; `gen_corpus.py` now skips that shape
  (`DROPPED_SHARED`, format rotation of later cases unchanged). For a required-flag change in a shared
  schema reached through array items, the reference lists the parent path with a stray trailing slash
  (`also at `alpha/items/`, ...`, `"properties":["alpha/items/",...]`). That is an unstated upstream
  quirk, which docs/AUTHORING-GUIDE.md says not to test; no other case's reference output has a
  trailing-slash path. The Docker image is unchanged (tests are not in it). Offline re-check with
  tests/test.sh (reference and trees built natively, go1.27.1): oracle 247/247 = 1, no-op 89/247 = 0,
  controls all 0 (date_format 237, list_of_types_order 235, request_required_detail 236, half_rc1 105,
  shared_flat_count 228); saved GPT-6.1 trials re-graded: CZ8i75J 247/247 = 1 (its only 3 failures were
  these cases), KNGuLUn 235/247 = 0, BqTbf5j 216/247 = 0, so GPT-6.1 is 1/3. Regenerating the corpus with
  the edited generator reproduces the 0.1.2 corpus exactly (`regress.diff.test1_test3` is still dropped by
  the `REF` prune step). Correction in the same line: `regress.*` is 51 (52 was stale since that prune).
- 0.1.1: corpus and verifier as validated above (250 cases); GPT-6.1 0/3.
