# gosqlx-parity: authoring notes

Style: **behaviour parity with a newer release** (as `oasdiff-parity` and `nginx-formatter-parity`).
The agent gets the old source and stripped binaries built from a later revision, and must make the
source behave the same by experimenting with them. The judged surface is stated in full; the release
notes in the instruction name each area without its rules.

## Provenance

- Repository: https://github.com/ajitpratap0/GoSQLX (Apache-2.0), Go, a SQL tokenizer/parser/AST/
  formatter library with a CLI (`cmd/gosqlx`).
- Base (agent source): `31b5b1c` (2026-07-30, merge of #528). Target (reference): `50fb716`
  (2026-10-11, #532). No release tags exist after v1.14.0 (2026-04-12), so commits are pinned.
- In range: #525 (tokenizer dialect reset on pool return), #526 (CLI `--dialect`), #527 (`?`
  placeholders for MySQL/MariaDB/SQLite), #529 (IS NOT NULL and ClickHouse parametric aggregate
  params kept in `SQL()`), #532 (parenthesized expressions preserved, fix #519), #534 (ClickHouse
  SAMPLE and ORDER BY ... WITH FILL round-trip), #535 (ClickHouse tuple/array element access `d.1`),
  plus CI/website/security PRs (#536-#540, #543, #567). Behaviour-relevant non-test Go: ~520 lines.
  The later perf batch (#544-#581, ~3.6k lines, intended behaviour-neutral) is deliberately excluded.
- `environment/repo` = `git archive 31b5b1c` **minus three committed build artefacts** (the two
  7.5 MB playground `gosqlx.wasm` files and the compiled `examples/cmd/cmd`; doc screenshots over
  200 kB) so the verifier's 2 MiB blob rule can apply, **plus `cmd/sqlrt/main.go`** (below).
- `environment/reference.patch` = `git diff --binary 31b5b1c 50fb716` without those artefacts.
  `solution/solve.sh` = the same minus go.mod/go.sum (security dependency bumps; offline container).

## Why a harness (`cmd/sqlrt`)

Through the CLI alone only three changes are visible (parentheses in `format`, `?`, `--dialect`):
the CLI formatter has its own renderer, which drops SAMPLE / WITH FILL / parametric arguments even at
the target. Most of the change set lives in the library's AST serialization. `cmd/sqlrt` is a small
round-trip tool (ours, ~120 lines, stdlib + public GoSQLX API: ParseWithDialect +
transform.FormatSQLWithDialect, Format, Normalize, Fingerprint, Transpile, ExtractTables/Functions
sorted) present **identically** in the agent's repo and in the reference build. The verifier always
builds the original copy (`tests/sqlrt_main.go`), so editing it cannot help.

## Behaviour changes, and how a careful agent finds each

| # | change | how it shows | how to find it |
|---|---|---|---|
| 1 | parentheses the user wrote are kept (new paren AST node through parser, SQL(), formatter, normalize/fingerprint/transpile) | `(a + b) * c` used to come back `a + b * c`: meaning changed | note 1; any probe with parentheses |
| 2 | `IS NOT NULL` re-serialized as `IS NOT NULL` (old: `IS NULL`!) | sqlrt sql/normalize/transpile | note 2 |
| 3 | ClickHouse parametric aggregates keep their parameters: `quantile(0.9)(x)` | sqlrt -dialect clickhouse | note 2 |
| 4 | ClickHouse `SAMPLE n [OFFSET m]` and `ORDER BY ... WITH FILL [FROM a] [TO b] [STEP c]` round-trip | sqlrt -dialect clickhouse | note 2 |
| 5 | ClickHouse `t.1` element access parses (old: syntax error) | sqlrt, CLI validate | note 3 |
| 6 | `?` placeholders tokenized for mysql/mariadb/sqlite (still an error for postgresql etc.) | sqlrt, CLI | note 4; per-dialect probing needed |
| 7 | CLI `--dialect` on format/validate/parse/lint/analyze, with name validation (invalid -> error exit) | CLI | note 5 |

## Hidden corpus (tests/corpus, tests/gen_corpus.py)

839 cases: 45 targeted queries (parentheses in arithmetic/boolean/CASE/function args/JOIN ON/HAVING/IN/
BETWEEN/subqueries/UPDATE/INSERT...SELECT/unary/concat/ORDER BY; IS [NOT] NULL in WHERE/CASE/JOIN/UPDATE/
DELETE; `?` per dialect; ClickHouse dot access, parametric aggregates, SAMPLE variants, WITH FILL variants;
CTE/UNION/window mixes; multi-statement; syntax error; empty) x (sqlrt -mode sql per dialect, two other
sqlrt modes, transpile, CLI format with/without --dialect, CLI validate exit code), and the repo's 170
`testdata/**/*.sql` files (dialect from their folder) x (sqlrt sql + one rotating mode, CLI format on half,
CLI validate on a third) as regression guards, plus 7 CLI flag cases. 555 sqlrt cases, 176 CLI stdout
cases, 108 CLI exit-code-only cases (validate/parse/lint/analyze print a temp file name or timings).
The generator drops cases where the reference differs between two runs (none after sorting the
extractors' output in sqlrt).

## Local validation (task image, --network none)

| tree | matched / 839 | reward |
|---|---|---|
| base (no-op) | 570 | 0 |
| oracle | 839 | 1 |
| controls/all_but_parens.sh (revert #532) | 699 | 0 |
| controls/all_but_cli_dialect.sh (revert #526) | 736 | 0 |
| controls/all_but_is_not_null_param_agg.sh (revert #529) | 794 | 0 |
| controls/all_but_qmark.sh (revert #527) | 817 | 0 |
| controls/all_but_ch_sample_fill.sh (revert #534) | 829 | 0 |
| controls/all_but_ch_tuple_dot.sh (revert #535) | 830 | 0 |
| controls/exec_reference.sh | 411 | 0 |

Reverting #525 (tokenizer dialect reset on pool return) scored 839/839: it is not observable when each
process parses once, so it was dropped from the release notes and its control removed.

Harbor under Docker Desktop/WSL (2026-10-12): oracle = 1, nop = 0.

Contamination probe (2026-10-12, GPT-6.1, no tools): does not know the changes, lists none.

## GPT-6.1 results (2026-10-12)

3/3 solved (E97x7km, GiMu5Fq, QUEp5CW: 839/839 each), 6.1M tokens, 1.56 agent h, $2.69
API-equivalent → **rejected** under the 0-2/3 gate. As feared, ~520 lines of mostly local grammar/
serializer changes, each named by a release note, are within reach; the parity style alone is not
enough without a larger or more intricate change set (compare nginx-formatter-parity, ~1000 lines incl.
directory/CLI semantics, 2/3; oasdiff-parity, ~600 lines of intricate shared-schema rules, 1/3).

## Risks / notes

- Smaller change set (~520 lines) than oasdiff-parity; difficulty comes from spreading one concept
  (parentheses) consistently through parser, AST, SQL(), the CLI formatter, normalize/fingerprint and
  transpile, plus ClickHouse grammar details. It may be solved; GPT results decide.
- `--dialect` name validation and messages: only exit codes and stdout are judged.
- `pkg/cbinding` tests need cgo; the image builds with CGO_ENABLED=0 and skips them in its warm-up.
