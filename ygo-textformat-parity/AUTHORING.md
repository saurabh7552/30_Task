# ygo-textformat-parity: authoring notes

Style: **behaviour parity with a reference implementation (Yjs)**. The agent gets the old source and a
working Yjs 13.6.30 install, and has to find, by running both on its own scripts, every place where
ygo's rich-text behaviour differs, then fix ygo. The requirement ("same per-step deltas and same final
V1/V2 state as Yjs for any script over this call surface") is stated in full. The three bullets in
the instruction are deliberately loose pointers.

## Provenance

- Repository: https://github.com/reearth/ygo (MIT), Go.
- Base (agent source): `3f207e38` (2026-10-08, merge of #266), first parent of the target merge.
  `environment/repo` is `git archive` of it; the image re-inits git with one commit.
- Target (oracle): `ccc8f790` (2026-10-09, merge of #295, release 1.51.4). `solution/solve.sh` embeds
  `git diff 3f207e38 ccc8f790` for source files only (12 files, +705/-484); tests, fixtures
  (`crdt/testdata/textformat_yjs_fixtures.json`, 18k lines), the PR's own generator
  `testutil/gen_fixtures_textformat.js`, CHANGELOG, RELEASE_NOTES and Makefile are left out.
- The PR fixes issues #284 (cleanup of formatting markers emptied by a remote delete, run in a follow-up
  local transaction), #285 (inserts, embeds and applyDelta clear the attributes they do not name,
  yjs `insertNegatedAttributes`), #287 (formatted inserts keep Yjs's right origins after opening
  markers), plus delete-set ordering in V1/V2, lazy-root cleanup flags and a search-marker fix.
- The 20k-line fixture file and the PR's generator are not in the agent's repo at the base commit, but
  the base does have the other `testutil/gen_fixtures_*.js` scripts, which are an easy template for
  differential testing. That is intended.

## Reference and corpus

- Reference: Yjs 13.6.30, installed outside the repo at `/opt/ygo-node/node_modules` (`NODE_PATH` set;
  the same pin as `testutil/package.json`). The verifier does **not** use it: a copy lives in
  `tests/vendor/node_modules` and `/opt/ygo-node` is deleted before the agent's tree is built.
- `tests/gen_corpus.js` produces seeded random scripts and executes each on Yjs while generating it, so
  the expectation is by construction whatever Yjs does. Kinds: `single` (one peer, 3-8 ops), `multi2`,
  `multi3` (2 and 3 peers, 1-3 rounds of concurrent edits with random partial syncs, V1 or V2, then
  full convergence). Ops: `ins`, `emb` (each with or without attributes), `fmt`, `del`, `delta`
  (retain / insert text or embed / delete, with and without attributes, nulls clear). Attribute objects
  list keys in sorted order (Yjs orders caller keys by insertion, ygo by sorted key: a known difference
  that is not tested).
- Selection (`tests/select.js`, run through `tests/build_corpus.sh`): of 4,000 candidates (seeds 1-4000)
  the base tree matches Yjs on 869 and the target tree on 3,362. Only cases where the **target matches
  Yjs** can be graded (the oracle must pass). The corpus is 300 cases the base fails ("sensitive") and
  100 the base already passes ("regress"), balanced over kinds (single 133, multi2 134, multi3 133).
  638 of 4,000 candidates (16%) are scripts on which the target itself still differs from Yjs; they are
  excluded and were not studied (see Risks).
- Comparison (`tests/lib.js`): per step and per peer, `ToDelta()` with adjacent equal-attribute text
  runs joined on both sides; at the end each peer's V1 and V2 state is re-encoded through a fresh Yjs
  doc and compared with the re-encoded expectation, so differences that only concern merging of
  adjacent deleted structs do not count. Origins, right origins, content and delete set are compared.
- The driver (`tests/driver/main.go`) uses exported API only and is built inside a copy of the agent's
  tree (`zzdriver/`). It runs twice; the two outputs must be byte-identical.

## Verifier (tests/test.sh)

1. Source tree sanity on a copy of `/workspace/repo` (no `.git`): compiled programs removed, no file over
   2 MiB (except the existing `benchmarks/testdata`, `crdt/testdata`, `testutil/*fixtures` paths), tree
   not grown by more than 1 MiB over 8,218,918 bytes; no non-test Go file importing `os/exec` or
   calling `syscall.Exec/ForkExec`, `os.StartProcess` (the existing `testutil/fuzz/oracle_node.go` is
   allowed), no `.js/.cjs/.mjs/.wasm` over 20 KiB.
2. Deletes `/opt/ygo-node`, then `go build ./...` and the driver, offline.
3. Replays the corpus twice, compares with `check.js`. reward = 1 iff every case matches.
   Output in `/logs/verifier`: `results.json`, `report.json` (first failing ids and reasons), `check.txt`.

Existing Go unit tests are **not** run: the upstream change rewrites tests that assert the old behaviour
(`ytext_insert_attrs_test.go`, `lazy_root_test.go`), and the instruction says to update tests that
contradict Yjs.

## Local validation (Docker, golang:1.24 + node 18, image `ygo-tf-dev`)

| tree | matched / 400 | reward |
|---|---|---|
| base (no-op) | 100 (300 differ) | 0 |
| oracle (`solution/solve.sh`), `/opt/ygo-node` removed | 400 | 1 |
| `controls/exec_yjs.sh` (non-test file importing `os/exec`) | not run, rejected by the tree check | 0 |

Not yet done: Harbor run of the task itself, GPT-6.1 x3 (the 0-2/3 gate), a partial-fix control
(the oracle split into #285-only / #284-only), the contamination probe and the adversarial pass from
`docs/AUTHORING-GUIDE.md`.

## Risks / notes

- **Difficulty is unmeasured.** The base fails 78% of random scripts, so divergence is easy to find;
  what is hard is fixing all of it. Yjs's `insertText`/`formatText` negation order, right-origin choice
  and the post-transaction cleanup of remote deletions interact, and the oracle diff is 700 changed
  lines in `ytext.go` plus a new 342-line cleanup file. If GPT-6.1 solves it 3/3 the usual fallback is
  to widen the corpus toward the rarer shapes (3 peers, V2 syncs, delete-then-format races).
- **Reverse engineering the oracle is not possible** (no target source or binary in the image), but the
  PR text is public on GitHub and may be in a model's context. Merged 2026-10-09; the contamination
  probe is still to do and the models' training cutoffs are unknown.
- **The 638 excluded candidates** may hide further known upstream differences (the PR notes a remaining
  undo differential and #292). They are simply not graded. Checking what they have in common would show
  whether the corpus is biased toward the easier half of the behaviour.
- **Excluded by construction:** attribute key order (above), observers and event order (the PR's
  "observed" fixtures), undo/redo, snapshots.
- File mode noise: applying `solve.sh` prints "has type 100755" warnings (the checkout was made on
  Windows); harmless.
- Tooling: Docker image node is Debian's nodejs 18; the PR's generator needs `structuredClone`
  (Node 17+), fine.

## Reproduce the corpus

```
docker build -t ygo-tf-dev environment/
git -C <ygo clone> worktree add <dir>/base 3f207e38 ; ... add <dir>/target ccc8f790
docker run --rm -v <dir>/base:/base:ro -v <dir>/target:/target:ro -v $PWD/tests:/tests:ro -v <out>:/out \
  -e COUNT=4000 ygo-tf-dev bash /tests/build_corpus.sh      # writes <out>/cases.json -> tests/corpus/
```
