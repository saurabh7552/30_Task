# Typer: new parameter display conventions in help and errors, assorted fixes, and a release-prep script

This repository is *Typer* at release 0.26.2. Evolve it so it delivers the changes below, as the following releases would. The existing test suite must keep passing (apart from tests that assert the old output formats described below, which change accordingly). Typer bundles its own copy of Click under `typer/_click`; the parameter/type changes below live there as well as in `typer/core.py`, `typer/main.py`, `typer/rich_utils.py` and `typer/cli.py`.

## Required changes

### 1. Type names and `<type>` metavars

1. Built-in parameter type names become short Python-like names: the string type is named `str` (was `text`), the integer type `int` (was `integer`), the integer range type `int range` (was `integer range`). Float (`float`, `float range`), bool (`boolean`), `uuid`, path-related (`path`, `file`, `directory`), `datetime` names stay. Errors derived from the name change accordingly: `'15.3' is not a valid int.`, `'invalid' is not a valid int.`.
2. Default metavar of a parameter (the text that describes its *type*): if the type provides its own metavar use it, else `<name>` where `name` is the type name (not uppercased; if the name is already wrapped in `<...>`, keep it). For `nargs != 1` append `...`. Examples: `<str>`, `<int>`, `<float>`, `<float range>`, `<path>`, `<file>` (Path with `dir_okay=False`), `<directory>` (Path with `file_okay=False`), `<uuid>`, tuple `tuple[str, int]` -> `<str int>...`, `tuple[Path, str]` -> `<path str>...`.
3. Choice-like types (enums, `Literal`) use `<a|b|c>` (e.g. `<one|two|three>`, `<x|y>`), for options and arguments alike, required or not. The old `{a|b}` (required argument) and `[a|b]` (option or optional argument) forms are gone. For options that hide choices (`show_choices=False`) the contents are the distinct type names of the choice values joined by `|`, still inside `<...>`.
4. `datetime` metavar becomes `<fmt1|fmt2|...>` (was square brackets), e.g. `<%Y-%m-%d|%Y-%m-%dT%H:%M:%S|%Y-%m-%d %H:%M:%S>`.
5. Help for ordinary options shows this type metavar (e.g. `--email <str> [required]`, `--network <simple|conv|lstm>`); range types keep their appended range text. Boolean flags show no type (no `<boolean>` anywhere).

### 2. Argument names

6. Arguments are now displayed by their (lowercase-preserving) name, not uppercased: parameter names are no longer lowercased when derived from declarations, so `ARG4` stays `ARG4`, `arg1` stays `arg1`. `human_readable_name` of an argument is its custom `metavar` if given, otherwise its name unchanged (`"my_arg_1"`; with `metavar="META_ARG"` it is `"META_ARG"`).
7. Usage line: required arguments render as `{name}`, optional ones as `[name]`; `...` is appended for variadic ones; e.g. `Usage: main [OPTIONS] {name}`, `[OPTIONS] [name]`, `[OPTIONS] [names]...`, `create [OPTIONS] {username} [lastname]`. A custom `metavar` is used in place of the name: `metavar="meta7"` renders `[meta7]` when optional, `{ARG8}` when required; a custom metavar that already starts with `[` is used as is (so `metavar="[VALUE]"` never becomes `[[VALUE]]`). `TyperArgument.make_metavar(ctx, *, usage=False)` takes the new keyword; the non-usage form (used for help records, and for the generated markdown docs from `typer ... utils docs`) is just the name or custom metavar (plus `:<type metavar>` only when the type supplies its own metavar, plus `...` when `nargs != 1`), with no brackets or braces. Example: Markdown docs now list `` * `user`: The name of the user ... `` and `` * `--name <str>`: ``, and show the usage `$ multiapp sub hi [OPTIONS] [user]`.
8. Error hints name the argument without type: `Missing argument 'name'.`, `Invalid value for 'arg3': 'invalid' is not a valid int.` (hint = `human_readable_name`, no more `'BIRTH:[...]'`, no uppercase).
9. Rich help table: the first column of an argument row shows its name (or custom metavar); the second ("types") column shows the argument's type metavar (`<int>` etc.; booleans omitted); options show their flags in the first columns and their type metavar in the types column. The old uppercase placeholder (`BAR`, `INTEGER RANGE`, `TEXT`) is gone; ranges show as `int range`/`float range` text.
10. Rename in `typer.rich_utils`: `STYLE_METAVAR` -> `STYLE_TYPES` (still `"bold yellow"`), `STYLE_METAVAR_SEPARATOR` -> `STYLE_TYPES_SEPARATOR` (`"dim"`), `MetavarHighlighter`/`metavar_highlighter` -> `TypesHighlighter`/`types_highlighter` (it dims the opening `[`/`<`, the `|` separators and the closing `]`/`>` with optional trailing `...`). The theme/highlight groups are renamed `types` and `types_sep` accordingly, and `OptionHighlighter` highlights `<...>` as `types`.
11. Options keep their declared case in the generated flag: a Python parameter `ARG5` gives `--ARG5` (and `--arg5` is "No such option"); `arg6` gives `--arg6`; underscores become dashes. If an option has a `metavar` whose dash-normalised, case-insensitively-equal spelling matches the parameter name (`arg9` with `metavar="ARG9"`), the flag is spelled like the metavar (`--ARG9`; `--arg9` is then unknown). Implement the flag-name choice as `typer.main.get_default_option_flag_name(name, metavar)`. Command names still lowercase via `get_command_name`.
12. `typer`'s own CLI (`typer/cli.py`): the `path_or_module` argument gets `metavar="PATH_OR_MODULE"`, so usage reads `Usage: typer [PATH_OR_MODULE] run [OPTIONS] {name}` and the hint `Try 'typer [PATH_OR_MODULE] run --help' for help.`
13. Error output with Rich: the usage line and the `Try '<command path> --help' for help.` line must be printed literally. A lowercase bracketed placeholder such as `[path_or_module]` (looks like a Rich markup tag) must not be swallowed: usage is printed as highlighted plain text (in the usage-command style) and the command path is escaped. Expected first line for an app whose callback has an optional `path_or_module` argument and a command `run(name)`: `Usage: typer [path_or_module] run [OPTIONS] {name}`, followed later by `Try 'typer [path_or_module] run --help' for help.`, exit code 2.

### 3. Help-text and default fixes

14. **Epilog** formatting in Rich help is consistent with the rest of the help text: the epilog is split into paragraphs on blank lines and the paragraphs are joined with a blank line between them (no longer a single linebreak), then rendered by the active markup mode. In `rich` mode single line breaks inside a paragraph are kept; in `markdown` mode they flow into one line (`This is the first conclusion Here is conclusion two`). A blank line separates `Just wrapping up:` from the following paragraph.
15. **Hidden commands** are skipped when help is rendered without Rich (rich markup mode `None`, or Rich not installed): `@app.command(hidden=True)`, `app.command("name", hidden=True)(fn)` and `add_typer(..., hidden=True)` entries must not be listed.
16. **Default display.** A `None` default shows no `[default: ...]`; a list/tuple default whose elements all render empty (for example a tuple of `None`s) shows nothing, instead of `None, None, None`.
17. **List defaults.** A variadic (`nargs=-1`) argument given zero values now always falls back to regular default resolution (environment variable, default map, then the parameter default), not only when `envvar` is set. `typer.Argument(["World"])` with no CLI values therefore yields `["World"]`, whether or not an envvar is configured; options with list defaults likewise keep using the default when not passed, and given values replace the default.
18. **`NoSuchOption`** message with suggestions is `<message> (Possible options: --a, --b)` — a plain string, no tuple/trailing comma formatting.
19. **`typer.launch(url, wait=...)` on Linux/BSD with `xdg-open`.** It starts `["xdg-open", url]` with `stdout=subprocess.DEVNULL, stderr=subprocess.STDOUT`; when `wait` is false (default) it does not wait and returns `0`; when `wait=True` it waits and returns the process's exit code.

### 4. Tutorial example sources

The example scripts under `docs_src/` are executed by the tests and must produce the new output. Make these edits (in both the plain and `_an` variants where both exist):
- `docs_src/arguments/help/tutorial002`, `003`, `004`, `007`, `008`: the docstring line is `Say hi to 'name' very gently, like Dirk.`
- `docs_src/first_steps/tutorial006` and `docs_src/options/help/tutorial001`, `002`: `Say hi to 'name', optionally with a --lastname.`
- `docs_src/commands/help/tutorial001`, `002`: help texts `Create a new user with username.` and `Delete a user with username.`; `tutorial004`: `[bold red]Delete[/bold red] a user with [italic]username[/italic].`; `tutorial005`: `**Delete** a user with *username*.`
- `docs_src/parameter_types/number/tutorial001` and `002`: the argument is renamed from `id` to `ID` (also in the `print(f"ID is {ID}")`), with the same min/max.
- `docs_src/parameter_types/uuid/tutorial001`: prints `User ID is {user_id}`.

### 5. `scripts/prepare_release.py`

Add a new module `scripts/prepare_release.py` (importable as `scripts.prepare_release`; the `scripts` directory has no package file and none is needed). It is a Typer app plus helpers:

- `BumpType` is a `Literal["major", "minor", "patch"]`; `app` is a `typer.Typer`.
- `bump_version(version, bump)`: `0.26.2` with major/minor/patch gives `1.0.0` / `0.27.0` / `0.26.3`. A version must be `X.Y.Z` (digits), otherwise `ValueError`.
- `update_version_file(content, version, version_file: Path) -> str`: `content` must contain exactly one line `__version__ = "X.Y.Z"` (else `RuntimeError`). If `version` is not strictly greater than the current version (numeric tuple comparison), raise `RuntimeError` whose message contains `must be greater`. Otherwise return the content with that line replaced.
- `update_release_notes(content, version, release_date: date, release_notes_file: Path) -> str`: `content` must start with `# Release Notes\n\n## Latest Changes\n` (else `RuntimeError`). If a `## <version>` heading (optionally followed by ` (<anything>)`) already exists, raise `RuntimeError` containing `already contain`. Otherwise insert `## <version> (<YYYY-MM-DD>)` right under `## Latest Changes`, separated by one blank line, with the previous "latest changes" text following it, e.g. `## Latest Changes\n\n## 0.26.3 (2026-05-28)\n\n### Fixes\n...`.
- `get_release_notes_body(content, version, release_notes_file) -> str`: find the `## <version>` heading (with or without a ` (date)` suffix); the body runs until the next heading of the form `## X.Y.Z` (optionally dated) or end of file — other `##` headings such as `## Highlights` belong to the body; strip it and return it with exactly one trailing newline. Raise `RuntimeError` containing `Could not find` if there is no such section, and containing `is empty` if the body is empty.
- CLI commands (names `prepare`, `current-version`, `release-notes`), all with Path options checked for existence:
  - `prepare BUMP --version-file F --release-notes-file R [--date YYYY-MM-DD]`: bumps the version in `F`, updates the notes in `R` and prints `Prepared release X.Y.Z (YYYY-MM-DD)`. `--date` defaults to today. Env vars: `PREPARE_RELEASE_BUMP`, `PREPARE_RELEASE_VERSION_FILE`, `PREPARE_RELEASE_RELEASE_NOTES_FILE`, `PREPARE_RELEASE_DATE`.
  - `current-version --version-file F`: prints the current version followed by a newline.
  - `release-notes --version-file F --release-notes-file R`: prints the notes body of the version currently in `F`, exactly as returned by `get_release_notes_body` (no extra newline).

## Notes
- `typer.testing.CliRunner` keeps working as before; tests only use `CliRunner()` with `invoke`.
- Documentation, workflows, README and `uv.lock` changes are not needed.
