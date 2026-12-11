# skillcheck-py

Python port of the Skillscript `parse()` + `lint()` front end, driven by the
`skillcheck` CLI. The reference implementation is TypeScript:

- source: `/opt/skillscript/src/parser.ts`, `/opt/skillscript/src/lint.ts`
  (+ the small helpers they import), CLI wrapper `/opt/skillscript/src/skillcheck-ref.ts`
- runnable reference: `skillcheck-ref [--options OPTIONS.json] SKILL_FILE`
  (Node.js 22.12.0, bundle at `/opt/skillscript/dist/skillcheck-ref.mjs`)

`examples/` holds a few cases with the reference output (`*.expected.json`,
`*.expected.exit`). `./compare.sh [DIR]` runs the reference and the port on
every case in a directory and compares stdout byte-for-byte plus the exit code.
