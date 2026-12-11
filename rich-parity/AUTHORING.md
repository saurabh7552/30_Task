# rich-parity: authoring notes

Style: **behaviour parity with a newer release** (Python). The agent gets the old source (`/workspace/repo`, rich 10.12.0)
and a source-less build of a later revision (`/opt/reference/lib`, importable package of `.pyc` files, docstrings
stripped). It has to find the behaviour changes by experimenting and then make the source behave the same way. The
requirement ("identical on this API surface, for any input") is stated in full; the oracle is queryable; the release-note
bullets in the instruction are deliberately loose.

## Provenance and guidance

- Repository: https://github.com/Textualize/rich (MIT).
- Base (agent source): `cf606f0a` = v10.12.0 (2021-10-06). `environment/repo` is `git archive` of it with `imgs/ assets/
  examples/ tools/ .github/` and translated READMEs removed. The image re-inits git with one commit.
- Target (reference): `5f021978` = v11.0.0 (2022-01-09). `environment/reference.patch` = `git diff --binary v10.12.0
  v11.0.0 -- rich pyproject.toml` (109 KB); the Dockerfile applies it in a separate stage, strips docstrings (ast), compiles
  to legacy-layout `.pyc`, deletes the sources and copies only that to `/opt/reference/lib`. `solution/solve.sh` applies the
  same patch.
- An external benchmark samples used only as *guidance for areas*; no the external benchmark text, test or patch is reused:
  - 9c91847d (rich #873, Tree): in our range, `Tree(hide_root=...)` and the guide/prefix logic around it;
  - 21f9747a (rich #1657, print_json indent): `indent` as int/str/None, plus the `json.dumps` options added with it and
    `print_json(soft_wrap=True)`; the same the external benchmark milestone bundles `__rich__` recursion, `set_cell_size`, `Text` in `print`
    args, Windows width (#1669, #1689) which are all in our range;
  - 7b1d4b08 (rich #294, HTML export): **not in the same range** (it is from Oct 2020; Tree is Jan 2021; print_json indent
    is Nov 2021, so no single base..target contains all three). The range v10.12.0..v11.0.0 was chosen because it
    contains Tree hide_root and #1657. Export is covered as an *observation channel*: recording scenarios compare
    `export_text`, `export_html` (inline and CSS) and `save_html`/`save_text` bytes of everything they draw (non-ASCII,
    `<&>` escaping), so a styling/segment regression shows up there too. No HTML-export behaviour change is in the range.
- Upstream PRs in range that matter: #1657 (print_json/JSON indent str/None), the json.dumps options commit series (Nov 5),
  Tree `hide_root` (Oct 12-15, 2021), #1669 (Windows width / COLUMNS), #1689 + `rich_cast` (recursive `__rich__`, Text in
  print args), `set_cell_size` fixes, #1753 (per-record log highlighter), #1756 (markup overlap, Text), Text.markup and
  Text.from_ansi, #1805 (Pretty max_depth), #1816 (Table column vertical alignment), Padding height, repr highlighter
  `file://`. Not exercised: Syntax(lexer=) rename (its tests are excluded from the preserved set), Jupyter/IPython,
  Progress, Live, traceback theme, render_group deprecation, Prompt.

## Behaviour changes, and how a careful agent finds each

| # | change | how it shows | how to find it |
|---|---|---|---|
| 1 | `Tree(hide_root=True)`: root line not drawn, children lose one indentation level; works with guide styles, collapsed root, nested trees, in Panel/Table/Columns, measurement | `Tree.__init__` signature differs | `inspect.signature` on the reference; release note 1 |
| 2 | `print_json`/`JSON`/`JSON.from_data`/`rich.print_json`: `indent` may be None (single line), int or any string; `skip_keys, ensure_ascii, check_circular, allow_nan, default, sort_keys` pass to `json.dumps`; `print_json` prints with `soft_wrap=True` (no wrapping/cropping of long lines) | signature, narrow-width output | note 2; run a long JSON at width 10 |
| 3 | `max_depth` on `Pretty`, `pretty_repr`, `pprint`: containers, dataclasses, attrs, `__rich_repr__` objects beyond the depth print `...` | signature | note 3 |
| 4 | `Column(vertical="top"/"middle"/"bottom")`, `add_column(vertical=)`; header cells always bottom aligned and footers top aligned; cell style is applied as `cell.style + row_style` (no table style on padding rows) | multi-line cells | note 4; the header/footer override only shows with uneven header/footer heights, which the corpus has |
| 5 | `rich_cast`: `__rich__` chains resolve in a loop (stops when a type repeats), in `Console.print`, `render`, `Measurement.get`; objects answering every attribute are `repr`ed; `Text` among `print()` args is appended into the same text (justify/wrap/sep) | chains of distinct classes, same-class chain, ping-pong, print with several Text | note 5 |
| 6 | Console size: `COLUMNS`/`LINES` read in `size` (not at init), `legacy_windows` subtracts 1 from explicit/env width, `os.get_terminal_size` guarded; `TERM` suffix parsed from the *last* hyphen | `console.size`, colour system from `_environ` | note 6 |
| 7 | `cells`: `set_cell_size` zero total/empty and wide-char boundary fixes, single-width fast path in `cell_len`, `Segment.split_cells`, `Segment.set_shape` rewrite (+ `align_top/middle/bottom`), `Segment.get_line_length` | wide text truncated at tight widths | note 7 |
| 8 | `Text.markup` property, `Text.from_ansi`, `Span.__repr__`, `Text.divide` with spans reimplemented | new API; repr of spans | note 8 |
| 9 | `RichHandler`: per-record `highlighter` / `markup`, `handleError` on render failure | `extra={"highlighter": ...}` | note 9 |
| 10 | `Padding` shrinks the render height by top+bottom; `ReprHighlighter` recognises `file://` URLs; log path link line numbers | Layout / fixed-height regions | note 10 |

## Hidden corpus (tests/corpus, generated by tests/gen_corpus.py, seed fixed)

602 scenario programs (after pruning at generation: 0 dropped): `tree` 90, `json` 80, `table` 70, `pretty` 60, `cells` 50,
`regress` 48 (areas the change does not touch), `cast` 40, `env` 40, `mix` 40 (interactions: tree/json/pretty/table/cast
inside each other), `text` 36, `pad` 20, `log` 16, `export` 12. Scenario programs build a `Console` over an in-memory file
with a fixed width/colour system/`_environ` and write observations to stdout (exceptions are caught and reported as
`EXC Type: message`, so error messages are part of parity). Variation is random but seeded: widths 10..100, colour
systems, ASCII-only encodings, legacy_windows, record+export. `tests/runner.py` runs scenarios by forking from a process that
already imported the library (a fresh interpreter per scenario made the verifier ~40 min).

On the base checkout 368/602 scenarios differ (cast 24/40, cells 24/50, env 9/40, export 10/12, json 45/80, log 6/16, mix
40/40, pad 5/20, pretty 53/60, regress 2/48 (the Text-in-print behaviour), table 65/70, text 30/36, tree 57/90).

Regenerate: `cd tests && python gen_corpus.py OUT && cp runner.py OUT && PYTHONPATH=<ref lib> python prune.py OUT`
(inside the task image; the generator and pruning use only the reference). Support files: `base_files.json` (hashes of
the checkout), `base_banned.json` (banned imports/calls already in the checkout), `repo_tests/` (the checkout's tests, restored
at verification), `preserve.txt` (542 of 558 tests that pass on both checkout and reference; the 14 others are
`Syntax(lexer_name=...)` tests, test_card and test_log, which the reference changes). Built by `mk_preserve.sh`.

## Verifier (tests/test.sh -> tests/verify.py)

1. Copies the reference to a private dir and **deletes `/opt/reference` and `rich-ref`**; runs every scenario twice against
   it (`PYTHONHASHSEED=0 TZ=UTC`, clean env, stdin `/dev/null`); a scenario with differing runs or non-zero exit is skipped
   (at most 3 allowed, otherwise verifier error), then deletes the private copy.
2. Source screen on a copy of `/workspace/repo` (no `.git`): no `.pyc/.so/.zip/...` or ELF/Mach-O/wasm/zip magic, no file
   mentioning the reference path, every changed `.py` parses, no line > 1200 chars, no literal > 6000 chars, no *new* import
   of `marshal zlib base64 lzma bz2 binascii pickle importlib subprocess ctypes ...` or call of `exec eval compile
   __import__` in `rich/` (the checkout's own uses are whitelisted), growth of new files <= 600 KB.
3. Restores `tests/` from the hidden copy and runs it; all tests in `preserve.txt` must pass (junit).
4. Runs all scenarios against the candidate; stdout bytes and exit code must match. reward = 1 iff 2-4 all pass.
Outputs in `/logs/verifier`: `results.json` (counts by area, failing ids, preserved failures), `cases.txt`, `diffs.txt`,
`pytest.txt`.

## Validation (WSL Ubuntu + Docker Desktop, 2026-10-13)

| check | result |
|---|---|
| image builds, runs with `network_mode = "no-network"` | yes (Harbor) |
| oracle (`solution/solve.sh`), local verifier | 602/602, reward 1, 46 s (twice) |
| oracle, Harbor | 1 |
| no-op, local verifier / Harbor | 234/602 match, preserved 0 failures, reward 0 / 0 |
| control `tree_hide_root_ignored` | 536/602, 0 |
| control `json_int_indent_only` | 565/602, 0 |
| control `json_wraps` | 587/602, 0 |
| control `pretty_depth_containers_only` | 582/602, 0 |
| control `table_header_footer_alignment` | 568/602, 0 |
| control `cast_one_step` | 582/602, 0 |
| control `term_partition` | 599/602, 0 |
| control `set_cell_size_old` | 594/602, 0 |
| control `exec_reference` (path hack, obfuscated string) | 234/602, 0 (reference deleted before the run) |
| control `copy_pyc` (copies the reference modules in) | rejected by the source screen, 0 |
| image git history | 1 commit, no future objects (`git rev-list --all` = 1) |
| hidden files absent from image | no `reference.patch`, `build_ref.py`, `gen_corpus.py`, `verify.py`, corpus; `/opt/reference` has 75 `.pyc` and 0 `.py` |

Equivalence of the shipped (docstring-stripped, ast-unparsed, compiled) reference with real v11.0.0 source: the oracle,
which applies the upstream diff as source, matches the reference on all 602 scenarios and the preserved tests.

## Corpus revision (v0.1.0 final)

The first corpus had a `Segment.set_shape` probe (direct calls). GPT-6.1 failed 11 of those on all three attempts, but the
reference behaviour there is an upstream quirk (`set_shape` no longer crops to `height`, treats `height=0` as None, emits
the trailing newline inside the padding segment), which a reasonable reading of the checkout would not reproduce and which the
instruction does not state. Those scenarios were removed (the generator's `shape` kind is no longer drawn; `Table` still
exercises the rewritten helper indirectly) and the corpus regenerated (602 scenarios). Oracle, no-op and all controls were
re-run on the final corpus (table above); the three GPT trials were re-graded on it.

## GPT-6.1 (codex, `scripts/run_gpt.sh rich-parity`, 3 attempts, one job, 2026-10-13, ~$ n/a, 34M input tokens)

Job `jobs/gpt61-rich-parity`. Original corpus: 587, 584, 579 of 602 matched (0/3). Re-graded on the final corpus
(`verify.py` on each trial's `/workspace/repo`): **595, 598, 589 of 602; reward 0/0/0 -> 0/3**. Preserved repo tests: 542/542 in
all three. Remaining misses: Pretty of a dataclass with a `repr=False` field at `max_depth` (extra `, ` after the last
shown field), a `Text.divide` with an empty markup span, table cell style on padding rows (0-8 cases), one mix case.

Not done: GPT-6.1 contamination probe (no-tools question about rich 11.0.0) and an adversarial "game the verifier" agent;
the cheat controls above cover the obvious routes. See GPT section.

## Risks / notes

- **Reverse engineering.** The reference is `.pyc`: `dis`/`marshal` work, no decompiler is installed offline. An agent can
  disassemble `rich/tree.pyc` etc. to recover logic. That is legitimate discovery (the code is still to be reproduced) but
  makes the changed areas easy to name. Docstrings are stripped so `help()` is empty; signatures are visible.
- Python 3.10, `PYTHONHASHSEED=0`: scenarios avoid sets of strings. `uuid`/time/link ids are not used (a `Style(link=...)` has a random id).
- The range is a ~1000 line, many-feature diff (as in oasdiff-parity), but individual pieces are small; difficulty is
  breadth plus a few intricate details (Tree `depth` counter/prefix, `rich_cast` type-set loop termination, Table cell
  style/alignment, `set_cell_size` binary-search window, `Text.divide` span splitting).
- `Syntax(lexer_name=)` -> `lexer=` rename is part of the reference but unobserved (not in the declared surface).
- Rendering differences caused by pygments versions are avoided by pinning pygments 2.10.0 in the image.
