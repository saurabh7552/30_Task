The terminal dashboards we ship use a patched build of the `rich` library. The branch that build came from has been lost. What is left:

- the deployed package, in this container as a rich installation without sources at `/opt/reference/lib`. Run any Python program against it with `rich-ref script.py` (or `rich-ref -c CODE`, `rich-ref -`). Prefer `rich-ref` over `PYTHONPATH=/opt/reference/lib python3 script.py`: plain Python puts the script's own folder first, so a script inside `/workspace/repo` would import the checkout instead;
- `/workspace/repo`: the checkout (rich 10.12.0) that branch started from. Python 3.10, offline, with pytest, attrs, pygments and commonmark installed.

We need `/workspace/repo` to become the source of the deployed build again: for any program using the API surface below, `import rich` from the repo must behave **exactly** like the deployed package, not just on the programs you try.

**API surface**: `Console` (construction options, `size` / `width` / `height`, colour-system and terminal detection from an explicit `_environ`, `print`, `print_json`, `rich.print_json`, `render`, `render_lines`, and the `export_*` / `save_*` methods of a recording console), `Tree`, `rich.json.JSON`, `rich.pretty` (`Pretty`, `pretty_repr`, `pprint`), `Table` and `Column`, `Text` (including conversion to and from strings), `Segment`, `rich.cells`, `Padding`, `Measurement`, `Layout`, `rich.logging.RichHandler`, and everything those draw through (`Panel`, `Columns`, `Rule`, `Align`, `Group`, `Styled`, markup, highlighters, ...). The deployed package may have new public parameters, properties, methods and functions on these. Find them by inspecting it (`inspect.signature`, `dir`, comparing with the checkout), and by experiment.

**How parity is judged**: a set of Python programs, each building consoles with fixed width, colour system and environment, drawing things, and writing what it observes (rendered bytes, return values, exceptions raised) to standard output. Each is run once against the deployed package and once against your tree, with no terminal, `PYTHONHASHSEED=0`, `TZ=UTC` and a clean environment. Standard output must be byte-identical and the exit code the same. For example:

```python
import io
from rich.console import Console
from rich.tree import Tree
buf = io.StringIO()
c = Console(file=buf, width=30, force_terminal=True, color_system="standard", legacy_windows=False, _environ={})
t = Tree("root"); t.add("a").add("b")
c.print(t)
print(repr(buf.getvalue()))
```

**What we remember from the release notes** (incomplete and imprecise; the deployed package is the specification wherever they disagree):

- Trees got a way to leave out their root line.
- Printing JSON follows `json.dumps` more closely: more of its options, a wider choice of indents, and long lines are no longer wrapped.
- Pretty printing can be limited in how deep it goes.
- Tables can align the content of a column vertically.
- Objects that render themselves through `__rich__` are resolved all the way, in more places, and `Text` among several `print` arguments is handled like text.
- Console size and colour detection from the environment changed on (legacy) Windows and for unusual `TERM` values.
- Truncating and padding text with wide characters was fixed.
- `Text` can be turned into and built from markup and ANSI-escaped strings.
- The logging handler can be told per record how to highlight.
- A few smaller changes in padding inside fixed-height areas and in what the repr highlighter recognises.

Within the API surface above, match the deployed package even where these notes mention no change (for example, how a table styles its cells). Outside that surface, keep the checkout's behaviour. The repo's own tests in `tests/` that describe unchanged behaviour must keep passing (`python -m pytest tests`); tests that contradict the deployed package may be updated.

Constraints:

- The result must be real source code in `/workspace/repo` that uses only the standard library and the installed packages. Your tree is checked without `/opt/reference` present, so it must not call, copy, load or embed the deployed package. Compiled files, archives, encoded blobs, `exec` / `eval` / `compile` / `importlib` / `marshal` / `zlib` / `base64` in library code are rejected, as is a tree that grew by more than 600 KB.
- You may study the deployed package in any way, including reading its compiled code (e.g. with `dis`); what you deliver must be your own source.
- Only the `rich/` package of your tree is put on the path when the parity programs run, so all library code must be inside `rich/`.
- String values in your code (not comments, docstrings or files under `tests/`) must not contain `/opt/reference`, `reference/lib` or `rich-ref`; a file that does is treated as a reference lookup and gives 0.
- Do not rely on the number or names of the programs used to judge parity.
