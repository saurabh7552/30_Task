# Behaviour notes for jsonargparse 4.52.0

These notes fill in details that `RELEASE-NOTES.md` leaves out (it points to documentation sections that are not
supplied). Our tests check what is written here. Where a message is given, the tests look for the quoted text
inside the full message, so extra words around it are fine.

## Import path policy (the `untrusted-configs` section)

### Where it applies

- Only import paths that come from parsed values are checked: class paths (including in `--*.help=...` values,
  `Any` with `validate_subclass_spec_in_any`, `FromConfigMixin.from_config` configs), `Callable` values, `type` and
  type-expression values (e.g. `subprocess.Popen | int`), and `ModuleType` values. Paths that come from code (type
  annotations, defaults, dumping a default, `register_type_on_first_use`) are never checked.
- This includes a class type that has subclasses disabled (`subclasses_disabled`): a string value is still tried as
  a class path first (as in 4.51, to tell it from a config file path), and if that path is denied the denial is
  not swallowed. Parsing fails with the usual `not allowed` error instead of the string being treated as something
  that is not a class path.
- `import_object(path)` checks the given path before importing anything, so a denied module is not even imported.
  After the import it also checks where the object really lives, so that a re-export under an allowed name does not
  get around the policy:
  - a module is checked by its `__name__`; a class or routine by `"<__module__>.<__qualname__>"` (so
    `some_module.os.system` is denied by the module `os.system` is defined in, `posix` on Linux, and
    `pickle.loads` re-exported under another name is denied by `_pickle`);
  - a `functools.partial` is also checked by the callable it binds (only by that, not by its own class
    `functools.partial`, so the error names the entry that denies the bound callable), and any other instance (not a
    class, module or routine) is also checked by its class (an `operator.attrgetter(...)` instance is denied by `operator`;
    `builtins.help`, an instance of `_sitebuiltins._Helper`, is denied by `_sitebuiltins` even when
    `builtins.help` itself is allowed);
  - objects that have no such location (no `__module__`, or `__module__` is `None`, or an instance whose class is
    allowed) need nothing more.

### Default deny list

Each entry denies that dot path and everything under it (`os` also denies `os.system`, but `cal` does not deny
`calendar`). The defaults are:

- `jsonargparse` (see below)
- execution: `builtins.eval`, `builtins.exec`, `builtins.compile`, `builtins.__import__`, `os`, `posix`, `nt`,
  `subprocess`, `_posixsubprocess`, `_winapi`, `multiprocessing`, `_multiprocessing`, `ctypes`, `_ctypes`, `runpy`,
  `code`, `codeop`, `pty`, `timeit`, `pdb`, `bdb`, `builtins.breakpoint`, `trace`, `cProfile`, `profile`, `doctest`
- deserialization: `pickle`, `_pickle`, `marshal`, `shelve`, `dbm`
- import machinery and installation: `importlib`, `_frozen_importlib`, `_frozen_importlib_external`, `_imp`,
  `pkgutil`, `zipimport`, `pydoc`, `builtins.help`, `unittest`, `sys`, `site`, `pip`, `pkg_resources`, `setuptools`,
  `distutils`, `venv`, `ensurepip`, `sysconfig`
- callable adapters and reflection: `functools`, `_functools`, `operator`, `_operator`, `inspect`, `types`, `ast`,
  `py_compile`, `compileall`, `builtins.getattr`, `builtins.setattr`, `builtins.delattr`, `builtins.vars`,
  `builtins.globals`
- filesystem and process lifetime: `shutil`, `tempfile`, `pathlib`, `signal`, `_signal`, `atexit`, `gc`, `resource`,
  `faulthandler`, `builtins.exit`, `builtins.quit`, `_sitebuiltins`
- file access: `builtins.open`, `codecs.open`, `io`, `_io`, `fileinput`, `mmap`, `fcntl`, `gzip`, `bz2`, `lzma`,
  `zipfile`, `tarfile`, `sqlite3`, `_sqlite3`, `logging.config`, `logging.handlers`, `logging.FileHandler`, `winreg`
- network and external launch: `socket`, `_socket`, `ssl`, `webbrowser`, `antigravity`, `asyncio`, `urllib`, `http`,
  `ftplib`, `smtplib`, `poplib`, `imaplib`, `nntplib`, `telnetlib`, `socketserver`, `xml`, `xmlrpc`, `wsgiref`

Other builtins (`builtins.print`, `builtins.int`, `builtins.sorted`, ...) are allowed.

### Settings

- `set_parsing_settings(import_path_denylist=[...], import_path_allowlist=[...])`. Entries are dot import paths
  (every part a Python identifier). Anything else (not a string, `my-pkg`, `os.`, `""`, `mypkg.*`, `a b`) raises
  `ValueError` with `import path` in the message, and then nothing of that call is applied.
- `*` is accepted only in the deny list and denies every path that no allow entry permits. `*` in the allow list
  raises `ValueError` with `'*' is only accepted in import_path_denylist`.
- Entries are added to the defaults and to the entries of earlier calls; they never replace them. Giving either
  setting, even an empty list, turns enforcement on.
- The most specific (longest) matching entry decides; if the same entry is in both lists in one call, allow wins,
  and a later call can switch an entry from denied to allowed or back. Example: allowing `functools.partial`
  allows only that path, `functools.reduce` stays denied by `functools`; allowing `functools` removes the default
  denial.
- Paths under `jsonargparse` are denied by default and can never be allowed: an allow entry `jsonargparse` or
  `jsonargparse.<anything>` raises `ValueError` with `Import paths under 'jsonargparse' can't be allowed`. A package
  that only starts with the same letters, e.g. `jsonargparse_tests`, is a different path and can be allowed.
- Like the other settings, the policy state lives in `_common.parsing_settings`. Our tests restore that dictionary
  (a shallow `patch.dict`) after each test, so store new values in it instead of changing a list or dict that is
  already there in place.

### Failure, warning and log messages

- When enforcement is on, a denied path raises `ImportDenied` whose message is
  `Importing '<path>' is not allowed, denied by the '<entry>' entry of the import path denylist.` followed by a hint
  to add it to `import_path_allowlist`. `<entry>` is the deny entry that matched (`'subprocess'` for
  `subprocess.Popen`, `'*'` for the wildcard). During parsing it reaches the user as the usual parse error, which
  contains `not allowed`.
- When enforcement is off (no setting given yet), a denied path gives a deprecation warning through the library's
  existing deprecation warning mechanism and the import goes ahead. Its message contains the denied path and
  `from v5.0.0 it will fail`, and it is shown once per distinct path.
- `get_settings_logger()` returns `null_logger` (from `_common`) unless debug mode is on (`JSONARGPARSE_DEBUG`), when
  it is a debug logger. For every entry given, it logs one of `Import path '<entry>' added as denied` (or
  `added as allowed`) for a new entry, `Import path '<entry>' already denied` (or `already allowed`) when nothing
  changes, and `Import path '<entry>' changed to allowed` (or `changed to denied`).

## Other exact messages and logs

Signature parameters (`<src>` is the import path of the function or method, as in the existing skip logs):

- No type annotation: debug log `"<name>" from "<src>" does not have a type annotation. Added as <type>, thus any
  value is accepted` where `<type>` is `type_to_str` of the type it got, e.g. `Union[NoneType, Untyped]` or
  `Union[int, Untyped]`. The full log line starts with `Parameter `.
- `None` default that makes the type optional: `"<name>" from "<src>" has None as default, so its type is changed to
  <type>.` with `<type>` being `type_to_str(Optional[...])` (only when the `None` default comes from the signature).
- Skipped because of the name: the existing skip log with the reason `Name starts with '_' and the parameter is not
  required.` (`Skipping parameter "_a0" from "<src>" because of: Name starts with '_' and ...`).
- `NotRequired` without default: `"<name>" from "<src>" is NotRequired and does not have a default`.
- Link target: `"<name>" from "<src>" is the target of a link, so it is not required`.
- With `fail_untyped=False` and `JSONARGPARSE_DEPRECATION_WARNINGS=all`, the existing deprecation warning for a
  required untyped parameter now says `In v5 the type will be set to Untyped but the parameter will remain required`.
- `fail_untyped="all"`: `ValueError` with `With fail_untyped='all', all parameters must have a supported type.`
- The add signature methods now check the `fail_untyped` value itself: anything other than `True`, `False` or
  `"all"` raises `ValueError` with `Expected 'fail_untyped' to be True, False or 'all', got: <repr of the value>`
  before any argument is added.

`register_type`:

- Each registration remembers the module that called `register_type` in a `module` attribute of the registered type
  object (`get_registered_type(T).module`); types that jsonargparse registers itself have `jsonargparse.typing`.
- Registering the same serializer and deserializer again is not a replacement and logs nothing. A different one
  replaces the old registration and logs on `get_settings_logger()`:
  `Type '<type __name__>' registered by module '<new module>' replaced the previous registration by module '<old module>'`.
- With `fail_already_registered=True` the old error is kept (`already registered with different serializer`).

Callable types with a class return type and instance factory protocols:

- A class path that is not a subclass of the return type: `Expected '<class path>' to be a subclass of <return type>.`
- A function that does not return the return type: `Expected '<import path>' to be a function that returns <return type>.`
- With the stubs resolver, when reading the return type from a stub fails, the parser logger gets the debug log
  `Failed to parse type stub for '<function __qualname__>' return type` (and the value is then rejected with the
  message above). The stubs return type is looked up with the existing helpers in `_stubs_resolver`
  (`get_stubs_resolver`, `get_arg_type`), which the tests replace with mocks.

Protocols and help:

- `_typehints.implements_protocol(value, protocol)` and `_typehints.is_instance_or_supports_protocol(value, protocol)`
  both return `True` for a plain Python function whose signature is compatible with a protocol whose only method is
  `__call__`, and `False` for a function given for any other protocol and for a builtin such as `len`.
- Such a function (one that implements a `__call__`-only protocol, including an instance factory protocol whose
  return type it returns) is also accepted as the default of an argument of that protocol type: parsing with no
  value gives back that same function object and dumping gives its import path. A function that does not fit
  still raises the existing `Subclass types require as default ...` error.
- `--x.help=<path of a function>` for such a protocol fails with `"<path>" is not a class, so it has no help`.
- `set` / `frozenset` of a class type: subclass specs are not hashable, so after parsing the value is a `list` of
  the subclass specs (`Namespace`s with `class_path` and `init_args`) and is dumped as a list; it becomes a set of
  instances only when instantiated. Sets of hashable values are still turned into a `set` / `frozenset` as before.
- A class type that is only a dictionary key (e.g. `Dict[BaseC, int]`) gets no `--*.help` option and no
  `known subclasses` text.

`NamedTuple` values:

- An object with fields that the tuple does not have: `Unexpected fields: {'z'}`; missing required fields:
  `Missing required fields: {'x'}`; an array with too many values: `Expected at most <number of fields> values`;
  a value that is neither an object nor an array: `Expected a NamedTuple <name>, given as an array or an object`.
  Arrays may leave out trailing fields that have defaults. Field types are resolved like any other annotation, so
  postponed annotations (`from __future__ import annotations`) work.
- Like the keys of a `TypedDict` argument already do in 4.51, each field of a `NamedTuple` argument also gets its
  own option `--<arg>.<field>` (fields that are themselves named tuples nest further, `--<arg>.<field>.<subfield>`),
  and these options appear in shell completion with their field types. Fields given this way are merged into the
  current value, so fields not given keep the value they have in the default.
- Help: for a single named tuple `--x.help` takes no value and is described as `Show the help for <Name> and exit.`.
  For a union, the description is `Show the help for the given <kind> ...` and a wrong value gives
  `"<value>" is not a <kind> ...`: with only typed dicts and named tuples the metavar is `NAME` and the kind is
  `typed dict`, `named tuple` or `typed dict or named tuple`; with classes too the metavar stays
  `CLASS_PATH_OR_NAME` and the kind is `class or named tuple` (or `class, typed dict or named tuple`).
