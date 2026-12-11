# Names our test code imports from jsonargparse's private modules

The 4.52.0 test suite imports these names directly, so a build that implements the release but names them
differently cannot be tested. Everything else about the design is yours.

| Import | What it is |
|---|---|
| `from jsonargparse._common import ImportDenied` | exception class, a subclass of both `ImportError` and `ValueError`, raised when an import path given as a value is not allowed by the import path policy; its message names, each in single quotes, the import path and the deny-list entry that matched it (see `BEHAVIOUR-NOTES.md`) |
| `from jsonargparse._common import check_import_path` | `check_import_path(path: str) -> None`: returns silently when the dotted import path is allowed; otherwise raises `ImportDenied` once enforcement is on (after either import path setting was given), and before that only emits the deprecation warning and returns |
| `from jsonargparse._common import get_settings_logger` | `get_settings_logger() -> logging.Logger`: the logger used for messages about parsing settings (there is no parser to take one from) |
| `from jsonargparse._typehints import Untyped` | a singleton type hint standing for a parameter without a type annotation; it accepts any value and is shown as `Untyped` in help, `type_to_str(Untyped)` gives `"Untyped"`; it can appear in unions, e.g. `Union[NoneType, Untyped]` |
| `from jsonargparse._typehints import ReadOnly` | the `ReadOnly` type qualifier (from `typing` or `typing_extensions`), or `None` when neither provides it |
| `from jsonargparse._optionals import LiteralString` | `LiteralString` (from `typing` or `typing_extensions`), or `None` when neither provides it |
