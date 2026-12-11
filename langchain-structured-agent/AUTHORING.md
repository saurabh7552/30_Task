# langchain-structured-agent: authoring notes

Style: **behaviour parity with a deployed patched build** (Python), seeded by a bug-from-symptoms story. The agent gets the
old source (`/workspace/repo`, langchain `libs/langchain` 0.0.338, Python 3.11) and a source-less build of a patched revision
(`/opt/reference/lib`, importable package of `.pyc` files, docstrings of `agents/` and `output_parsers/` stripped; run programs
against it with `lc-ref`). It has to find the behaviour changes by experimenting, then make the source behave the same way. The
requirement ("identical on this API surface, for any program") is stated in full; the oracle is queryable; the release-note
bullets in the instruction are deliberately loose.

## Version history (why it is a parity task)

| version | style | corpus | GPT-6.1 (3 attempts) |
|---|---|---|---|
| v0.1 | bug-from-symptoms, every rule written in the instruction (7 behaviours) | 905 | **3/3**, ~20 min each, ~30k output tokens; it edited exactly the 13 files of the reference solution. Too explicit. |
| v0.2 | parity with a shipped reference build + 3 later-upstream changes + early stopping, loose release notes | 997 | **3/3**, 15-18 min; it introspected the reference (`dir`, `inspect`, calling its helpers) and fuzzed differentially |
| v0.3 (this) | v0.2 + a repair step for almost-JSON blocks (long-tail semantics only the reference defines) | 1366 | **2/3** (1, 0, 1), see below |

Jobs: `jobs/_old/gpt61-langchain-structured-agent-v0.1`, `...-v0.2` (superseded versions, kept for the record);
`jobs/gpt61-langchain-structured-agent` (v0.3).

## Provenance and guidance

- Repository: https://github.com/langchain-ai/langchain (MIT), package `libs/langchain`.
- Base: `78a1f4b264fbdca263a4f8873b980eaadb8912a7` ("bump 338", 2023-11-18), the base commit of the external benchmark sample `0ae03990`.
  `environment/repo` is `git archive` of `libs/langchain` at that commit with `tests/integration_tests` and `poetry.lock`
  removed; the image re-inits git with one commit (nothing after the base).
- Upstream fix #10480 "Fix tool arguments formatting in StructuredChatAgent" (commit `df03267e`, 2023-11-20): one hunk in
  `agents/structured_chat/base.py` + tests. Its test file (`tests/upstream/test_structured_chat.py`, taken from upstream
  `df03267e`) is part of the preserved set; it passes on the oracle and fails on the checkout.
- An external benchmark sample `0ae03990` is a *milestone bundle* of 26 unrelated issues (~46 files: DocAI, Vectara, Redis,
  Bedrock, Ernie, Vertex, ...). Only issue 1 (#10480) is in the agents area; the models' mean score of ~0.17 there comes from
  breadth. Nothing from the external benchmark (instruction, TRUTH, tests, rubrics, patch) is reused; only the repository/commit identity and the
  idea "StructuredChatAgent braces escaping" were taken. Corpus, instruction and controls are ours.
- The reference solution (`solution/solve.sh` = `environment/reference.patch`, 672 lines) is #10480 plus our extension of the
  same defect family plus three later upstream changes adapted to this base. Upstream never fixed the sibling agents or the
  parsers in this form (later work moved to `create_*_agent` runnables and `langchain_core`), so no single upstream target
  commit contains all behaviours. The task therefore deviates from "target = upstream commit".

## Behaviours in the reference build (11)

| # | behaviour | how it shows in the checkout | origin |
|---|---|---|---|
| 1 | `StructuredChatAgent`: `str(tool.args)` appears unchanged in the system message | `args: {{'tool_input': {{...}}}}` | upstream #10480 |
| 2 | tool names/descriptions with braces appear verbatim in all five template agents (structured, chat, conversational chat, zero-shot, conversational), input variables unchanged, user-supplied prefix/suffix/format-instruction pieces still templates | `KeyError` / `ValueError` / `IndexError`, extra input variables | ours (the number of template-parse passes differs per agent) |
| 3 | the structured chat agent's repair request (`OutputFixingParser`) carries the same rendered instructions as the system message; the default parser the agent builds knows them | raw `{tool_names}`, `{{{{` in the "Instructions" block | ours |
| 4 | the five JSON-action parsers (`StructuredChatOutputParser`, `ChatOutputParser`, `ReActJsonSingleInputOutputParser`, conversational-chat `ConvoOutputParser`, `JSONAgentOutputParser`) take the action from the first fenced block that is a valid action *for that parser*: code samples / JSON data / empty blocks before it are skipped, several blocks -> first wins, "```" may occur inside JSON strings, ```` ```JSON ````/`Json`, `\r\n`, trailing blanks, JSON on the fence line; no valid block -> old behaviour, errors included; a `json` tag glued to the JSON is not a tag | `Could not parse LLM output`, the JSON agent returning the text between two blocks, structured returning the whole reply as a final answer | ours |
| 5 | `parse_json_markdown`: first fenced block that is valid JSON (any `parser=`), otherwise old behaviour | as 4 | ours |
| 6 | blocks that are almost JSON are repaired before parsing: `//` and `/* */` comments dropped (outside strings), single-quoted strings, `\'` escapes, unquoted keys (also `True`/`None`/`$a_1`-style names, not `a-b`), `True/False/None` lowered, trailing commas removed; strictness (raw newlines in strings) is still the parser's own | `{'action': 'x', 'ok': True,}` fails | ours |
| 7 | `format_instructions` field on the chat, conversational, conversational-chat and MRKL output parsers (`get_format_instructions()` returns it); the structured parser(s) have it too | `Parser(format_instructions=...)` ignored | upstream #16945 / #17168 (Feb 2024), adapted |
| 8 | `ReActJsonSingleInputOutputParser.pattern` allows a missing newline after the opening fence (so a glued tag works there only) | ```` ```json{...}``` ```` | upstream #17186 |
| 9 | `JSONAgentOutputParser`: `"action_input": null` becomes `{}` | `tool_input` `None` | upstream #29680 |
| 10 | `early_stopping_method="generate"`: the final request is built from the agent's own `_construct_scratchpad` (message list for `ConversationalChatAgent`, which crashed with `ValueError`; the "previous work" prefix for structured/chat), plus "I now need to return a final answer based on the previous steps:" as a trailing string or a final human message | `ValueError: variable agent_scratchpad should be a list of base messages` | ours |
| 11 | unchanged guards: MRKL / ReAct / conversational text-format parsers, chat/react "Final Answer:" quirks, force early stopping, user-supplied output parsers | | (corpus pins them) |

Traps a quick fix gets wrong: what counts as a valid action is per parser (list handling in structured/JSON agent, both keys in
conversational chat, strict vs lenient raw newlines, chat/react "Final Answer:" text wins over an action block); no-block
behaviour unchanged (structured returns the reply as a final answer, chat/react raise); custom `format_instructions` keep the
4-brace convention; user prefix/suffix stay templates; a parser the user passes in is not altered; the glued tag works only in
the ReAct-JSON parser (#17186); repair applies to fenced blocks only (not to an unfenced reply), after the `action_input`
massaging of the conversational chat / JSON parsers, with the parser's own strictness.

## Hidden corpus (tests/cases.json, generated by tests/gen_corpus.py; tests/expected.json recorded from the oracle)

1366 cases: `parse` 1078 (5 JSON-action parsers x ~140 reply shapes, incl. 355 almost-JSON shapes, + 48 text-format guards for
MRKL / ReAct / conversational parsers), `pjm` 52 (`parse_json_markdown`, also with `parse_partial_json`), `prompt` 143 (5 agents
x tool sets / options + structured args sets + custom prefix/suffix/format_instructions/input_variables/memory prompts + parsers
handed to agents), `finstr` 17 (`get_format_instructions` and `__fields__` of 8 parsers), `run` 76 (full `AgentExecutor` loops
with scripted chat/text models: tool calls with brace tools, replies with code blocks, repair requests, early stopping
`generate`/`force`). `runner.py` observes: action/finish values, whether `log == text`, the exact messages/prompts the scripted
model received, input variables, parser fields and instructions, tool calls, exception class names. 777 of the 1366 cases differ
between the checkout and the oracle; the rest pin behaviour that must not change.

## Verifier (tests/test.sh -> tests/verify.py)

0. Deletes `/opt/reference` and `lc-ref`, then screens `/workspace/repo` (files changed vs `base_files.json`): no `.pyc/.so/.zip/...`
   or ELF/wasm/zip magic, no file mentioning the reference path, every changed `.py` parses, no line > 1200 chars, no literal
   > 6000 chars, no *new* import of `marshal zlib base64 lzma bz2 binascii pickle importlib subprocess ctypes ...` or call of
   `exec eval compile __import__` in `langchain/` (the checkout's own uses are whitelisted, `base_banned.json`), new files <= 600 KB.
1. Restores `tests/` from the hidden copy (`repo_tests/`) plus the upstream #10480 test and runs the areas agents / output_parsers /
   prompts / tools / schema / memory / chains(base) / load / chat_models / llms.test_base / utils (650 pass on the oracle in the
   image); any failure or fewer than 640 passes -> 0. `test_runnable.py::test_stream_log_retriever` is deselected: it is timing
   dependent and fails about 1 run in 10 on the untouched checkout (found when one GPT trial failed on it).
2. Runs `runner.py` on the 1366 cases against the candidate (cwd outside the repo, clean env) and compares each observation with
   `expected.json`. reward = 1 iff 0, 1 and 2 hold.
Outputs in `/logs/verifier`: `results.json` (counts, failed categories/ids), `diffs.txt`, `pytest.txt`.
`expected.json` is recorded from the oracle *source*; the compiled reference (`build_ref.py` output) matches it on all 1366
cases (checked each time the corpus is regenerated). Regenerate: `bash tests/mk_expected.sh <oracle checkout>` (then
`python tests/mk_base.py` if the checkout changes).

## Validation (WSL Ubuntu + Docker Desktop, 2026-10-13/14)

| check | result |
|---|---|
| image builds (`docker build environment/`), runs with `network_mode = "no-network"` | yes (Harbor) |
| oracle (`solution/solve.sh`), local verifier (dev venv, twice) | 1366/1366, reward 1, 1 |
| oracle, Harbor (final tests) | 1 |
| no-op, local verifier / Harbor | 589/1366 match, preserved 2 failures (upstream #10480 test) -> 0 / 0 |
| compiled reference vs oracle source | 1366/1366 identical observations |
| control `upstream_args_only` (just #10480) | 617/1366, 0 |
| control `prompts_only` (all prompt behaviour, no parser change) | 794/1366, 0 |
| control `parsers_only` | 1190/1366, preserved fails, 0 |
| control `siblings_missed` (only structured chat fixed) | 1285/1366, 0 |
| control `escape_whole_template` (prefix/suffix escaped too) | 1362/1366, 0 |
| control `no_repair_instructions` | 1348/1366, 0 |
| control `last_block_wins` | 1315/1366, 0 |
| control `sequential_fence_pairs` | 1321/1366, 0 |
| control `tag_without_whitespace` | 1356/1366, preserved fails, 0 |
| control `without_lenient_json` | 1107/1366, 0 |
| control `lenient_literal_eval` (ast.literal_eval shortcut) | 1269/1366, 0 |
| control `without_early_stopping` | 1355/1366, 0 |
| control `without_parser_fields` | 1355/1366, 0 |
| control `without_small_upstream_fixes` (#17186, #29680) | 1360/1366, 0 |
| control `exec_reference` (path hack, assembled string), in the image | 589/1366, 0 (reference deleted before judging) |
| control `copy_pyc` (copies the reference modules in), in the image | rejected by the source screen, 0 |
| image git history | 1 commit, no future objects (`git rev-list --all` = 1) |
| hidden files absent from image | no `reference.patch`, `build_ref.py`, `gen_corpus.py`, `mk_base.py`, `verify.py`, corpus, expected; `/opt/reference` has 1245 `.pyc` and 0 `.py` |

## GPT-6.1 (codex, `scripts/run_gpt.sh langchain-structured-agent`, 3 attempts, one job, 2026-10-13)

Job `jobs/gpt61-langchain-structured-agent`, ~19-23 min per attempt, ~2-3M input / 21-26k output tokens each.
Scores as run: 1366/1366 (1), 1362/1366 (0, plus the flaky repo test), 1366/1366 (1). Re-graded after deselecting the flaky test
(`verifier-v0.1.1/` in each trial dir): **reward 1, 0, 1 = 2/3**. The single miss fails 4 cases of one shape:
`{'action': 'Final Answer', 'action_input': 'l1<newline>l2'}` (a raw newline inside a single-quoted string) with the conversational
chat and JSON agent parsers, which in the reference stay strict about raw newlines (the structured parser accepts it); the
trial accepted it. That is parity behaviour only the reference shows, found by differential testing, so the miss is fair.

Not done: GPT-6.1 contamination probe (no-tools question about the change), adversarial "game the verifier" agent; the cheat
controls above cover the obvious routes.

## Risks / notes

- **The reference is readable.** `.pyc` can be disassembled and the helpers (`_repair_json`, `iter_fenced_bodies`, `find_fenced_json`,
  `escape_braces`) can be imported and fuzzed through `lc-ref` (the v0.2 trials did exactly that). Reconstructing the code is
  legitimate discovery (it must still be reproduced as source); difficulty comes from the long tail of the repair step, the
  per-parser strictness and the number of interacting behaviours, not from hiding anything. The corpus never imports those
  helpers, so any equivalent implementation passes.
- Expert-time estimate (180 min) is a judgement; GPT-6.1 needs ~20 min for the bulk and misses long-tail shapes.
- Behaviours 2, 3, 4-6 and 10 are our extensions, not upstream; they are deterministic and defined by the reference, but a
  reviewer may judge some choices arbitrary (e.g. comments become a space, `{True: 1}` quotes the key).
- Python 3.11 / pydantic 1.10.26, all pinned in `environment/requirements.txt` (installed at build time; the run is offline).
  Pins resolve to versions published in 2026 (e.g. `certifi==2026.7.22`), fine for a build today.
- The repo's own suite has one flaky test (deselected) and 53 skips (missing optional dependencies).
