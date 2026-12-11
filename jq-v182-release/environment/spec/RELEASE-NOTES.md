# jq 1.8 (from 1.7.1): what changed

This is the project changelog for jq 1.8.0, 1.8.1 and 1.8.2 with issue links and commit hashes removed. It says what changed, not how. Library and CLI code is under `src/`.

# 1.8.2

This is a patch release with security fixes and bug fixes since 1.8.1, along with new builds for Windows arm64 and Docker arm/v7.
Full commit log can be found at <https://github.com/jqlang/jq/compare/jq-1.8.1...jq-1.8.2>.

## Security fixes

- CVE-2026-32316: Fix heap buffer overflow in `jvp_string_append` and `jvp_string_copy_replace_bad`.
- CVE-2026-33947: Limit path depth to prevent stack overflow in `jv_setpath`, `jv_getpath`, `jv_delpaths`.
- CVE-2026-33948: Fix NUL truncation in the JSON parser.
- CVE-2026-39956: Fix `_strindices` missing runtime type checks.
- CVE-2026-39979: Fix out-of-bounds read in `jv_parse_sized()`.
- CVE-2026-40164: Randomize hash seed to mitigate hash collision DoS attacks.
- CVE-2026-40612: Limit containment check depth to prevent stack overflow in `contains`.
- CVE-2026-41256: Fix NUL truncation in program files loaded with `-f`.
- CVE-2026-41257: Fix signed-int overflow in `stack_reallocate`.
- CVE-2026-43894: Reject numeric literals longer than `DEC_MAX_DIGITS`.
- CVE-2026-43895: Reject embedded NUL bytes in module import paths.
- CVE-2026-43896: Limit recursive object merge depth to prevent stack overflow.
- CVE-2026-44777: Detect circular module imports to prevent stack overflow.
  - A module that imports itself, directly or through other modules, makes the program fail to compile with the error `jq: error: circular import of <resolved module path>` on stderr (non-zero exit).
- CVE-2026-47770: Guard deep structural equality and comparison recursion.
- CVE-2026-49839: Fix heap-buffer-overflow in raw file loading.
- CVE-2026-54679: Tighten string length bounds and propagate invalid jv in implode.
- GHSA-gf4g-95wj-4q4r: Fix use-after-free in `args2obj()` array argument path. 
- GHSA-hj52-j2c9-r8r4: Fix signed-int overflow in `tokenadd` to prevent buffer overflow.
- Limit the number of function parameters and definitions to prevent SEGV. 
  - The limit is 4095 function parameters or local function definitions in one function body. Going over it is a compile error printed exactly as these two lines (no filter or caret line):

    ```
    jq: error: too many function parameters or local function definitions (max 4095)
    jq: 1 compile error
    ```
- Pre-allocate `tokenbuf` for string parser to avoid undefined behavior. 
- Avoid stack overflow when freeing deeply nested values.
- Fix memory leaks and double frees. 

## Releasing

- Add builds for Windows arm64. 
- Support arm/v7 architecture in Docker images. 
- Update GPG signing key.  
- Add `artifact-metadata` permission for actions/attest. 
- Upload attestation bundle as a release artifact, allowing unauthenticated
  verification via `gh attestation verify --bundle jq-attestation.json`.
  

## CLI changes

- Improve error message truncation with closing delimiters. 
- Remove extra space from `die` function output. 
- Fix raw input flag not to corrupt multi-byte characters. 
- Fix crash when importing a module with errors twice. 
- Increase the maximum printing depth from 256 to 10000. 

## Changes to existing functions

- Fix `rtrimstr("")` always outputting `""`. 
- Fix infinite loop and undefined behavior in `del(.[nan])`. 
- Refactor `@uri` and `@urid` to fix multi-byte UTF-8 corruption. 
- Fix `tonumber` and `toboolean` to reject strings with embedded null bytes. 
- Fix undefined behavior in modulo operator. 
- Fix reversed pointer subtraction in `f_env` bounds check. 
- Fix missing validity check in `f_strflocaltime` after `f_localtime`. 
- Fix year 2038 problem on 32-bit platforms. 
- Use `//` instead of `//=` in `from_entries` definition. 

## Build and test changes

- Drop `strptime` test using non-portable `%F`. 
- Limit oniguruma depth to 1024 in `jq_fuzz_execute`. 
- Fix localization test for time formatting functions. 
- Fix expected value assertion. 
- Fix typo in tests/jq.test. 
- Refactor `tm2jv` to handle fractional seconds. 
- Fix `jq_fuzz_parse_stream`: use iterative parser API for streaming mode. 
- Fix crashes and resource leaks in `jq_testsuite`. 
- Support building with `--disable-maintainer-mode` and source != build dir. 
- Add Solaris support. 
- Respect `SOURCE_DATE_EPOCH` while generating man page. 
- Fix undefined pointer arithmetic in UTF-8 helpers.  
- Fix one-byte over-read in `BASE64_DECODE_TABLE`. 

## Documentation changes

- Add wiki link to navigation bar. 
- Add missing word in manual for rawfile. 
- Fix typo "stder" to "stderr". 
- Fix buttons in tutorial to toggle labels when clicked on. 
- Fix "happened" spelling in tutorial changelog entries. 

# 1.8.1

This is a patch release to fix security, performance, and build issues found in 1.8.0.
Full commit log can be found at <https://github.com/jqlang/jq/compare/jq-1.8.0...jq-1.8.1>.

## Security fixes

- CVE-2025-49014: Fix heap use after free in `f_strftime`, `f_strflocaltime`.
- GHSA-f946-j5j2-4w5m: Fix stack overflow in `node_min_byte_len` of oniguruma.

## CLI changes

- Fix assertion failure when syntax error happens at the end of the query. 

## Changes to existing functions

- Fix portability of `strptime/1` especially for Windows. 

## Language changes

- Revert the change of `reduce`/`foreach` state variable in 1.8.0.
  This change was reverted due to serious performance regression. 

## Documentation changes

- Add LICENSE notice of NetBSD's `strptime()` to COPYING. 

## Build improvements

- Fix build on old Mac with old sed. 

# 1.8.0

We are pleased to announce the release of version 1.8.0.
This release includes a number of improvements since the last version.
Note that some changes may introduce breaking changes to existing scripts,
so be sure to read the following information carefully.
Full commit log can be found at <https://github.com/jqlang/jq/compare/jq-1.7.1...jq-1.8.0>.

## Releasing

- Change the version number pattern to `1.X.Y` (`1.8.0` instead of `1.8`). 
- Generate provenance attestations for release artifacts and docker image. 

  ```sh
  gh attestation verify --repo jqlang/jq jq-linux-amd64
  gh attestation verify --repo jqlang/jq oci://ghcr.io/jqlang/jq:1.8.0
  ```

## Security fixes

- CVE-2024-23337: Fix signed integer overflow in `jvp_array_write` and `jvp_object_rehash`.
  - The fix for this issue now limits the maximum size of arrays and objects to 536870912 (`2^29`) elements.
- CVE-2024-53427: Reject NaN with payload while parsing JSON.
  - The fix for this issue now drops support for NaN with payload in JSON (like `NaN123`).
    Other JSON extensions like `NaN` and `Infinity` are still supported.
- CVE-2025-48060: Fix heap buffer overflow in `jv_string_vfmt`.
- Fix use of uninitialized value in `check_literal`. 
- Fix segmentation fault on `strftime/1`, `strflocaltime/1`. 
- Fix unhandled overflow in `@base64d`. 

## CLI changes

- Fix `--indent 0` implicitly enabling `--compact-output`. 

  ```sh
  $ jq --indent 0 . <<< '{ "foo": ["hello", "world"] }'
  {
  "foo": [
  "hello",
  "world"
  ]
  }
  # Previously, this implied --compact-output, but now outputs with new lines.
  ```

- Improve error messages to show problematic position in the filter. 

  ```sh
  $ jq -n '1 + $foo + 2'
  jq: error: $foo is not defined at <top-level>, line 1, column 5:
      1 + $foo + 2
          ^^^^
  jq: 1 compile error
  ```

- Include column number in parser and compiler error messages. 
- Fix error message for string literal beginning with single quote. 

  ```sh
  $ jq .foo <<< "{'foo':'bar'}"
  jq: parse error: Invalid string literal; expected ", but got ' at line 1, column 7
  # Previously, the error message was Invalid numeric literal at line 1, column 7.
  ```

- Improve `JQ_COLORS` environment variable to support larger escapes like truecolor. 

  ```sh
  JQ_COLORS="38;2;255;173;173:38;2;255;214;165:38;2;253;255;182:38;2;202;255;191:38;2;155;246;255:38;2;160;196;255:38;2;189;178;255:38;2;255;198;255" jq -nc '[null,false,true,42,{"a":"bc"}]'
  ```

- Add `--library-path` long option for `-L`. 
- Fix `--slurp --stream` when input has no trailing newline character. 
- Fix `--indent` option to error for malformed values. 
- Fix option parsing of `--binary` on non-Windows platforms. 
- Fix issue with `~/.jq` on Windows where `$HOME` is not set. 
- Fix broken non-Latin output in the command help on Windows. 
- Increase the maximum parsing depth for JSON to 10000. 
- Parse short options in order given. 
- Consistently reset color formatting. 
  - With `-C`, every token is written as `ESC[<color>m<token>ESC[0m` on its own: each `[`, `]`, `{`, `}`, object key, `:`, `,` and scalar value. A closing bracket gets one start code, like any other token. The `:` and `,` inside an object use the object colour; the `,` between array elements uses the array colour. Spaces, newlines and indentation are written outside the colour codes (uncoloured). Example (default colours, `\e` = ESC): `jq -Ccn '[{"a":true},null]'` prints `\e[1;39m[\e[0m\e[1;39m{\e[0m\e[1;34m"a"\e[0m\e[1;39m:\e[0m\e[0;39mtrue\e[0m\e[1;39m}\e[0m\e[1;39m,\e[0m\e[0;90mnull\e[0m\e[1;39m]\e[0m` and a newline; without `-c` the same codes are used, with the newline/indent and the space after `:` placed between the coloured tokens. The colour test in the 1.7.1 `tests/shtest` shows the old bytes.

## New functions

- Add `trim/0`, `ltrim/0` and `rtrim/0` to trim leading and trailing white spaces. 

  ```sh
  $ jq -n '" hello " | trim, ltrim, rtrim'
  "hello"
  "hello "
  " hello"
  ```

- Add `trimstr/1` to trim string from both ends. 

  ```sh
  $ jq -n '"foobarfoo" | trimstr("foo")'
  "bar"
  ```

- Add `add/1`. Generator variant of `add/0`. 

  ```sh
  $ jq -c '.sum = add(.xs[])' <<< '{"xs":[1,2,3]}'
  {"xs":[1,2,3],"sum":6}
  ```

- Add `skip/2` as the counterpart to `limit/2`. 

  ```sh
  $ jq -nc '[1,2,3,4,5] | [skip(2; .[])]'
  [3,4,5]
  ```

- Add `toboolean/0` to convert strings to booleans. 

  ```sh
  $ jq -n '"true", "false" | toboolean'
  true
  false
  ```

- Add `@urid` format. Reverse of `@uri`. 

  ```sh
  $ jq -Rr '@urid' <<< '%6a%71'
  jq
  ```

## Changes to existing functions

- Use code point index for `indices/1`, `index/1` and `rindex/1`. 
  - This is a breaking change. Use `utf8bytelength/0` to get byte index.
- Improve `tonumber/0` performance and rejects numbers with leading or trailing
  white spaces. 
  - This is a breaking change. Use `trim/0` to remove leading and trailing white spaces.
- Populate timezone data when formatting time. This fixes timezone name in
  `strftime/1`, `strflocaltime/1` for DST. 
- Preserve numerical precision on unary negation, `abs/0`, `length/0`. 
- Make `last(empty)` yield no output values like `first(empty)`. 
- Make `ltrimstr/1` and `rtrimstr/1` error for non-string inputs. 
- Make `limit/2` error for negative count. 
- Fix `mktime/0` overflow and allow fewer elements in date-time representation array. 
- Fix non-matched optional capture group. 
- Provide `strptime/1` on all systems.  
- Fix `_WIN32` port of `strptime`. 
- Improve `bsearch/1` performance by implementing in C. 
- Improve `unique/0` and `unique_by/1` performance. 
- Fix error messages including long string literal not to break Unicode characters. 
- Remove `pow10/0` as it has been deprecated in glibc 2.27. Use `exp10/0` instead. 
- Remove private (and undocumented) `_nwise` filter. 

## Language changes

- Fix precedence of binding syntax against unary and binary operators.
  Also, allow some expressions as object values. 
  - This is a breaking change that may change the output of filters with binding syntax as follows.

  ```sh
  $ jq -nc '[-1 as $x | 1,$x]'
  [1,-1]    # previously, [-1,-1]
  $ jq -nc '1 | . + 2 as $x | -$x'
  -3        # previously, -1
  $ jq -nc '{x: 1 + 2, y: false or true, z: null // 3}'
  {"x":3,"y":true,"z":3}    # previously, syntax error
  ```

- Support Tcl-style multiline comments. 

  ```sh
  #!/bin/sh --
  # Can be use to do shebang scripts.
  # Next line will be seen as a comment be of the trailing backslash. \
  exec jq ...
  # this jq expression will result in [1]
  [
    1,
    # \
    2
  ]
  ```

- Fix `foreach` not to break init backtracking with `DUPN`. 

  ```sh
  $ jq -n '[1, 2] | foreach .[] as $x (0, 1; . + $x)'
  1
  3
  2
  4
  ```

- Fix `reduce`/`foreach` state variable should not be reset each iteration. 

  ```sh
  $ jq -n 'reduce range(5) as $x (0; .+$x | select($x!=2))'
  8
  $ jq -nc '[foreach range(5) as $x (0; .+$x | select($x!=2); [$x,.])]'
  [[0,0],[1,1],[3,4],[4,8]]
  ```

- Support CRLF line breaks in filters. 
- Improve performance of repeating strings. 

## Documentation changes

- Switch the homepage to custom domain jqlang.org. 
- Make latest release instead of development version the default manual. 
- Add opengraph meta tags. 
- Replace jqplay.org with play.jqlang.org 
- Add missing line from decNumber's licence to `COPYING`. 
- Various document improvements. , , ,
  , , , ,
  ,, , , ,
  , , 

## Build improvements

- Fix build with GCC 15 (C23). 
- Fix build with `-Woverlength-strings` 
- Fix compiler warning `type-limits` in `found_string`. 
- Fix compiler error in `jv_dtoa.c` and `builtin.c`. 
- Fix warning: a function definition without a prototype is deprecated. 
- Define `_BSD_SOURCE` in `builtin.c` for OpenBSD support. 
- Define empty `JV_{,V}PRINTF_LIKE` macros if `__GNUC__` is not defined. 
- Avoid `ctype.h` abuse: cast `char` to `unsigned char` first. 
- Remove multiple calls to free when successively calling `jq_reset`. 
- Enable IBM z/OS support. 
- Fix insecure `RUNPATH`. 
- Avoid zero-length `calloc`. 
- Move oniguruma and decNumber to vendor directory. 

## Test improvements

- Run tests in C locale. 
- Improve reliability of `NO_COLOR` tests. 
- Improve `shtest` not to fail if `JQ_COLORS` and `NO_COLOR` are already set. 
- Refactor constant folding tests. 
- Make tests pass when `--disable-decnum`.  
- Disable Valgrind by default during testing. 

## Details our tests check that the entries above do not spell out

These are part of the 1.8.2 behaviour our checks expect, written out because the changelog entries are terse.

### Build and test suite

- New builtins `have_literal_numbers` and `have_decnum` (both arity 0): `have_literal_numbers` returns true when the build preserves number literals; `have_decnum` returns true when jq was built with the decNumber library (the default build, as in our checks) and false with `--disable-decnum`. The 1.8 tests and manual examples use them to pick the expected output, e.g. `if have_decnum then ... else ... end`.
- The 1.8 suite adds `tests/uri.test` and a runner script `tests/uritest` (it runs `uri.test` the same way `tests/base64test` runs `base64.test`). Our copy of `tests/` contains it, but it only runs under `make check` if `tests/uritest` is listed in `TESTS` in your `Makefile.am`, so add it there.

### Error messages

- Values quoted inside error messages (type errors such as `string ("...") cannot be negated`, `... and ... cannot be added`, index errors, object-key errors, `@base64d` errors) are shown in their JSON form cut to at most 29 bytes (it was 14 in 1.7). If the JSON text is longer, it is cut at a UTF-8 character boundary and `...` is added, followed by the closing `"`, `]` or `}` when the text started with one; the whole result still fits in 29 bytes. Examples: `string ("very-long-long-long-long...") cannot be negated`; `string ("Not base64 data") is not valid base64 data` (short enough to show whole).
- Index errors always show the key's type and its value in parentheses: `Cannot index number with string ("a")`, `Cannot index number with string ("")`, `Cannot index object with number (0)`, `Cannot index string with number (1.5)` (1.7 wrote `with string "a"` and only the type for other keys).
- Syntax errors no longer end with `(Unix shell quoting issues?)` / `(Windows cmd shell quoting issues?)`: `jq: error: syntax error, unexpected '%', expecting end of file at <top-level>, line 1, column 1:`.
- Compile-time errors in a filter are followed by the filter line (indented by 4 spaces) and a line of `^` under the offending part; `column` is the 1-based column of its first character. For object keys that are not strings the offending part is the key expression inside the parentheses: `{(0):1}` gives `Cannot use number (0) as object key at <top-level>, line 1, column 3:` with one `^` under `0`; `. as {(true):$foo} | $foo` gives column 8 with `^^^^` under `true`. A non-parenthesised key expression such as `{1+2:3}` gives only `May need parentheses around object key expression` at column 2 with `^^^` under `1+2`. Module or include metadata errors mark the whole metadata expression, e.g. `module (.+1); 0` gives `Module metadata must be constant` at column 8 with `^^^^^` under `(.+1)`. Undefined variables and labels mark the reference, e.g. `. as $foo | break $foo` gives `$*label-foo is not defined` at column 13 under `break $foo`.
- `ltrimstr/1` and `rtrimstr/1` on non-string input or argument raise the same errors as `startswith/1` and `endswith/1`: `startswith() requires string inputs` and `endswith() requires string inputs`.
- `_strindices/1` (used by `indices/1` and `index/1` on strings) now checks its types: a non-string input raises `<type> (<value>) cannot be searched, as it is not a string`, and a non-string argument raises `<type> (<value>) is not a string` (both in the usual `type (value)` form described above, e.g. `object ({}) is not a string`).
- `trim`, `ltrim` and `rtrim` on a non-string input raise exactly `trim input must be a string` (the same text for all three).
- The C `bsearch/1` raises `<type> (<value>) cannot be searched from` when its input is not an array, e.g. `object ({"a":1}) cannot be searched from`.
- `"abc" * 1000000000` (string repetition whose result would be too large) raises `Repeat string result too long`.
- Assigning to an array index above the array size limit (`2^29` elements), e.g. `.[999999999] = 0`, raises `Array index too large`.
- `@urid` raises `string ("...") is not a valid uri encoding` for input that is not valid percent-encoding: a `%` not followed by two hex digits (`abc%`, `abc%f`, `abc%g`, `%FX...`) or bytes that do not decode to valid UTF-8 (truncated or malformed multi-byte sequences such as `%F0%93%81` or `%F0%C0%81%8E`).

### Depth limits

- The new depth limits are all 10000 levels and raise these errors when exceeded (a structure exactly 10000 levels deep still works): `setpath`, `getpath`, `delpaths` with a path longer than 10000 elements raise `Path too deep`; `contains` deeper than that raises `Containment check too deep`; recursive object merge (`*`) raises `Object merge too deep`; deep structural equality (`==`) raises `Equality check too deep`; ordering comparisons (as used by `sort`, `unique`, `<` and so on) raise `Comparison too deep`.

### Language and functions

- After the binding precedence change, `reduce` and `foreach` take any such expression as their source too: `[-reduce -.[] as $x (0; . + $x)]` on `[1,2,3]` gives `[6]`, and `reduce .[] / .[] as $i (0; . + $i)` uses every value of `.[] / .[]`.
- Object values may also be `if ... end` and `try ...` expressions without parentheses (`{x: if true then 1 else 2 end}`, `{x: try 1, y: try error catch 2, z: if true then 3 end}`), and `if ... end` can be followed by a postfix suffix such as `[]` (`if true then [.] else . end []`).
- `try BODY` and `try BODY catch HANDLER` are now terms, like `if ... end`: they can be used wherever a term can (as an operand, after unary `-`, as an object value), and BODY and HANDLER each stop before any binary operator (`|`, `,`, `//`, `or`, `and`, comparisons, `+`, `-`, `*`, `/`, `%`) that follows them. So `try error("x") catch 10 * 2` is `(try error("x") catch 10) * 2` and gives `20`, `try 5 + 1` is `(try 5) + 1`, and `try error("x") // "d"` gives `"d"`. Use parentheses for a longer body or handler: `try (A | B) catch (C + D)`.
- `mktime` accepts a broken-down time array with as few as 3 elements `[year, month, day]`; missing elements count as 0 (`[2024,8,21] | mktime` is `1726876800`).
- `strflocaltime("")` (an empty format) returns the empty string instead of an error.
