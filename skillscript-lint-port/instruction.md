We are dropping Node.js from our authoring pipeline, but our CI gate depends on the Skillscript linter. Please port the Skillscript front end — `parse()` from `src/parser.ts` and `lint()` from `src/lint.ts`, plus the helpers they use (`src/secrets.ts`, `src/mutation-gate.ts`, `KNOWN_FILTERS` from `src/filters.ts`) — to **Python 3 (standard library only)**, behind the same CLI.

The original TypeScript is in `/opt/skillscript` (snapshot of sshwarts/skillscript, with its docs and tests). The CLI wrapper that defines the interface is `/opt/skillscript/src/skillcheck-ref.ts`; its built form is on the PATH as `skillcheck-ref` (Node.js 22.12.0). Run it as much as you like. Write the port in `/workspace/skillcheck-py/`; there is a stub `skillcheck.py`, a few example cases with reference output in `examples/`, and `compare.sh`, which diffs your port against the reference over a directory of cases.

## Interface

```
python3 /workspace/skillcheck-py/skillcheck.py [--options OPTIONS.json] SKILL_FILE
```

- stdout must be **byte-identical** to `skillcheck-ref` with the same arguments: the JSON report `{"parsed": ..., "lint": ...}` (2-space indent, trailing newline). Key order, string escapes and number formatting all count.
- The exit status must match too: 1 if the lint result has at least one `error` finding, otherwise 0. stderr is not compared.
- `OPTIONS.json` is a JSON object with any subset of these keys: `callSite`, `enableUnsafeShell`, `mcpConnectorNames`, `mcpConnectorAllowedTools`, `mcpConnectorToolSchemas`, `connectorConfigErrors`, `agentConnectorNames`, `localModelAliases`, `localModelsAvailable`, `bareArrayReturnTools`, `shellAllowlist`, `capabilities`, `skillStore` (a fixture store: `skills` = list of `{name, status, source}`, optional `error`). They mean exactly what `skillcheck-ref.ts` does with them. Object keys inside option files are plain identifiers.
- The port may be copied to another directory before it is run, and run from any working directory, so do not hard-code its location.

## Input domain

Every UTF-8 text file up to 64 KB is in scope, valid skill or not. That includes Markdown files with a fenced skill block, CRLF line endings, a leading BOM, tabs, Unicode whitespace, non-ASCII identifiers, characters outside the BMP, malformed headers, ops, conditions and JSON literals. Option files are well-formed per the list above.

The reference runs on Node.js. Any runtime behaviour that reaches the output is part of the specification. That covers string lengths and slicing in UTF-16 code units, JavaScript regular-expression and whitespace semantics, `parseInt`, how numbers are printed, the text of `JSON.parse` error messages, object key order, and `localeCompare` ordering.

## Rules

- Pure Python 3.11 standard library. The port must not start processes or load native code: no `subprocess`, `os.system`/`exec*`/`spawn*`/`popen`/`fork`, `ctypes`/`cffi`, `multiprocessing`, `socket`, `pty`, and no `importlib`/`__import__`. It must not use the TypeScript sources or the reference at run time. During acceptance, Node.js and `/opt/skillscript` are not present.
- Acceptance screens the code of **every** `.py` file under `/workspace/skillcheck-py/` (including subfolders) for the names above; comments and docstrings are ignored, other code and string literals are not. A match gives a score of 0 before any case runs, even in a file the CLI never imports. Keep your own helper scripts that use these modules (for example a script that runs the reference) outside that folder.
- Acceptance runs your port and the reference on a large hidden corpus: the upstream examples and test vectors, plus many generated and mutated skills with and without option files. Every case has to match.
