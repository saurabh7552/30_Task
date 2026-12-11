Our config pipeline formats every nginx file with a patched `nginx-formatter` build that we deployed a few weeks ago. The branch it was built from is gone. What we still have:

- the deployed binary, copied into this container as `/opt/reference/nginx-formatter`;
- `/workspace/repo`: the nginx-formatter checkout (v2.3.0) that branch started from. Build it with `go build -o /tmp/nginx-formatter .`; the Go module cache is pre-filled and there is no network.

We need `/workspace/repo` to become the source of the deployed build again: `go build .` in the repo must produce an `nginx-formatter` that behaves **exactly** like `/opt/reference/nginx-formatter` on the command surface below, for any input, not just the inputs you try.

**Command surface** (paths are relative, run from the directory that holds them; no other flags):

- `nginx-formatter format` with `-i`/`--input` (a file, a directory, or `-`), `-o`/`--output`, `-n`/`--indent`, `-c`/`--char` (`space`, `tab`, `\s`, `\t`, or anything else), `--check`, `--quiet`, or a single positional path instead of `--input`; combinations of these, including invalid ones;
- the legacy root flags `-input`, `-output`, `-indent`, `-char` (no subcommand).

**How parity is judged:** each invocation runs in a fresh directory holding the input file or directory tree, with stdin from a file for `-i -` and empty otherwise. What must match the reference:

- the exit code, always;
- standard output, byte for byte, for `-i -` and for `--check` runs;
- for every other run, the files left in that directory afterwards: every path, its exact bytes, and where each symbolic link points (permissions and ownership are not compared).

Standard error is never compared, nor is the progress text a normal (writing) run prints, `--help`, `version`, `--diff`, or `serve`/WebUI behaviour.

**What we remember from the release notes** (incomplete, and not precise; the binary is the specification wherever they disagree):

- `return` arguments are no longer rewritten.
- Tokenizing follows nginx more closely: some characters only mean something at the start of an argument.
- Files keep their line endings, and a byte order mark no longer survives formatting.
- Malformed input (unterminated quotes or variables, a stray trailing backslash, binary or non-UTF-8 content, absurdly deep nesting) is refused instead of being "repaired" and written back.
- Blank lines around closing braces and at the end of a file were tidied, and `if (...)` conditions lost a stray space.
- Embedded Lua (`*_by_lua_block`) is less likely to be altered, and comments next to braces survive a second format.
- The CLI grew stdin/stdout formatting, `--check` for CI, a positional path, `\s`/`\t` spellings for the indent character, and a directory run with no `--output` formats the directory itself. Files that are not configs, and symbolic links, are left alone.

Anything the notes do not mention should still behave as the checkout does today. Run the reference against your own experiments and compare with your build until you cannot find a difference.

Constraints:

- The result must be real source code in `/workspace/repo`. Your build is checked without `/opt/reference` present, so it must not call, copy or embed the reference binary; compiled programs left in the tree are ignored (the checker builds from source), but a tree with any file over 2 MiB, or that grew by more than 1 MiB over the original checkout, is rejected.
- `go build ./...` must keep working. Keeping the Go package APIs unchanged is not required; update or remove existing tests where they contradict the reference.
