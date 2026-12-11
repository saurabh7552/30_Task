#!/bin/bash
# Reference solution: the upstream change set v4.51.0..v4.52.0 of mauvilsa/jsonargparse, package sources only
# (jsonargparse/); tests, docs, CHANGELOG and packaging files are left out.
set -euo pipefail
cd "${REPO:-/workspace/repo}"
git apply --whitespace=nowarn <<'UPSTREAM_PATCH'
diff --git a/jsonargparse/__init__.py b/jsonargparse/__init__.py
index 56afdf4..b7c34bb 100644
--- a/jsonargparse/__init__.py
+++ b/jsonargparse/__init__.py
@@ -71,4 +71,4 @@ __all__ += _util.__all__
 __all__ += _deprecated.__all__
 
 
-__version__ = "4.51.0"
+__version__ = "4.52.0"
diff --git a/jsonargparse/_actions.py b/jsonargparse/_actions.py
index 62d3a55..33ff1d4 100644
--- a/jsonargparse/_actions.py
+++ b/jsonargparse/_actions.py
@@ -1,5 +1,6 @@
 """Collection of useful actions to define arguments."""
 
+import inspect
 import os
 import re
 import sys
@@ -9,7 +10,15 @@ from contextlib import contextmanager
 from contextvars import ContextVar
 from typing import Any
 
-from ._common import Action, NonParsingAction, get_parsing_setting, is_subclass, is_subclasses_disabled, parser_context
+from ._common import (
+    Action,
+    ImportDenied,
+    NonParsingAction,
+    get_parsing_setting,
+    is_subclass,
+    is_subclasses_disabled,
+    parser_context,
+)
 from ._loaders_dumpers import get_loader_exceptions, load_value
 from ._namespace import Namespace
 from ._optionals import _get_config_read_mode, ruamel_support
@@ -22,6 +31,7 @@ from ._util import (
     get_import_path,
     import_object,
     indent_text,
+    iter_to_or_str,
     iter_to_set_str,
     load_config_path_context,
     merge_config,
@@ -288,6 +298,8 @@ class _ActionConfigLoad(Action):
         def resolve_class(class_path):
             try:
                 return import_object(resolve_class_path_by_name(self.basetype, class_path))
+            except ImportDenied:
+                raise
             except Exception:
                 return None
 
@@ -321,7 +333,7 @@ class _ActionConfigLoad(Action):
             with load_config_path_context(cfg_path), change_to_path_dir(cfg_path):
                 cfg = parser._apply_actions(cfg, parent_key=self.dest)
             return cfg
-        except SubclassesDisabledError as ex:
+        except (SubclassesDisabledError, ImportDenied) as ex:
             raise TypeError(f'Parser key "{self.dest}":\n{indent_text(str(ex))}') from ex
         except (TypeError,) + get_loader_exceptions() as ex:
             str_ex = indent_text(f"- {ex}")
@@ -342,15 +354,15 @@ class _ActionHelpClassPath(NonParsingAction):
             super().__init__(**kwargs)
 
     def update_init_kwargs(self, kwargs):
-        from ._typehints import get_help_types, is_protocol, is_typed_dict
+        from ._typehints import get_help_types, is_namedtuple, is_protocol, is_structured_value_type, is_typed_dict
 
         self._typehint = kwargs.pop("_typehint")
         self._help_types = get_help_types(self._typehint)
-        typed_dicts = [t for t in self._help_types if is_typed_dict(t)]
-        # a subscripted generic typed dict is a generic alias instead of a class, see get_typed_dict_type
-        assert self._help_types and all(isinstance(b, type) for b in self._help_types if b not in typed_dicts)
+        # a subscripted generic typed dict or named tuple is a generic alias instead of a class
+        structured = [t for t in self._help_types if is_structured_value_type(t)]
+        assert self._help_types and all(isinstance(b, type) for b in self._help_types if b not in structured)
         # a single type means that the help refers to it, so no value is expected
-        single_type = len(self._help_types) == 1 and (is_subclasses_disabled(self._help_types[0]) or bool(typed_dicts))
+        single_type = len(self._help_types) == 1 and (is_subclasses_disabled(self._help_types[0]) or bool(structured))
         self._basename = iter_to_set_str(t.__name__ for t in self._help_types)
 
         if len(self._help_types) == 1:
@@ -363,13 +375,15 @@ class _ActionHelpClassPath(NonParsingAction):
             self._kind = "subclass of"
             if any(is_protocol(b) for b in self._help_types):
                 self._kind = "subclass or implementer of protocol"
-            if typed_dicts:
-                # a typed dict is given by name, since it doesn't accept a class path
-                if len(typed_dicts) == len(self._help_types):
+            if structured:
+                # a typed dict or named tuple is given by name, since it doesn't accept a class path
+                kinds = ["typed dict"] if any(is_typed_dict(t) for t in structured) else []
+                kinds += ["named tuple"] if any(is_namedtuple(t) for t in structured) else []
+                if len(structured) == len(self._help_types):
                     kwargs["metavar"] = "NAME"
-                    self._kind = "typed dict"
                 else:
-                    self._kind = "class or typed dict"
+                    kinds.insert(0, "class")
+                self._kind = iter_to_or_str(kinds)
             msg = f"the given {self._kind} "
 
         kwargs["default"] = SUPPRESS
@@ -382,15 +396,15 @@ class _ActionHelpClassPath(NonParsingAction):
         return self.print_help(args)
 
     def resolve_help_type(self, value, option_string):
-        from ._typehints import implements_protocol, is_typed_dict, resolve_class_path_by_name
+        from ._typehints import implements_protocol, is_structured_value_type, resolve_class_path_by_name
 
         if self.nargs == 0 or (self.nargs == "?" and value is None):
             return self._help_types[0]
-        typed_dict = next((t for t in self._help_types if is_typed_dict(t) and t.__name__ == value), None)
-        if typed_dict:
-            return typed_dict
-        # typed dicts excluded since they don't have subclasses that a class path could refer to
-        class_types = tuple(t for t in self._help_types if not is_typed_dict(t))
+        structured = next((t for t in self._help_types if is_structured_value_type(t) and t.__name__ == value), None)
+        if structured:
+            return structured
+        # structured value types excluded, they don't have subclasses that a class path could refer to
+        class_types = tuple(t for t in self._help_types if not is_structured_value_type(t))
         val_class = None
         if class_types:
             try:
@@ -399,6 +413,8 @@ class _ActionHelpClassPath(NonParsingAction):
                 raise TypeError(f"{option_string}: {ex}") from ex
         if not any(is_subclass(val_class, b) or implements_protocol(val_class, b) for b in class_types):
             raise TypeError(f'{option_string}: "{value}" is not a {self._kind} {self._basename}')
+        if not inspect.isclass(val_class):  # a function that implements a callable protocol
+            raise TypeError(f'{option_string}: "{value}" is not a class, so it has no help')
         return val_class
 
     def print_help(self, call_args):
@@ -560,7 +576,7 @@ class ActionParser:
             ValueError: If the parser parameter is invalid.
         """
         self._parser = parser
-        if not isinstance(self._parser, import_object("jsonargparse.ArgumentParser")):
+        if not isinstance(self._parser, __import__("jsonargparse").ArgumentParser):
             raise ValueError("Expected parser keyword argument to be an ArgumentParser.")
 
     @staticmethod
diff --git a/jsonargparse/_cli.py b/jsonargparse/_cli.py
index 7772f2b..7976ae6 100644
--- a/jsonargparse/_cli.py
+++ b/jsonargparse/_cli.py
@@ -9,6 +9,7 @@ from ._core import ArgumentParser
 from ._deprecated import deprecation_warning_cli_return_parser, get_implicit_auto_cli_components
 from ._namespace import Namespace, dict_to_namespace
 from ._optionals import get_doc_short_description
+from ._signatures import FailUntyped
 from ._util import capture_parser, default_config_option_help
 
 __all__ = ["auto_cli", "auto_parser"]
@@ -31,7 +32,7 @@ def auto_cli(
     set_defaults: dict[str, Any] | None = None,
     as_positional: bool = True,
     return_instance: bool = False,
-    fail_untyped: bool = True,
+    fail_untyped: FailUntyped = True,
     parser_class: type[ArgumentParser] = ArgumentParser,
     **kwargs,
 ):
@@ -43,6 +44,11 @@ def auto_cli(
     arguments and runs one of the functions or class methods depending on what
     was parsed.
 
+    Inspired by `Fire <https://pypi.org/project/fire/>`__, though with
+    fundamental differences: arguments are derived from type hints and
+    validated against them, instead of being guessed from the given values; and
+    return values are not printed, they are given back to the caller.
+
     Args:
         components: One or more functions/classes to include in the command line interface.
         args: List of arguments to parse or ``None`` to use ``sys.argv``.
@@ -51,7 +57,8 @@ def auto_cli(
         as_positional: Whether to add required parameters as positional arguments.
         return_instance: Whether class components should be instantiated directly and returned,
             i.e. without exposing class methods as subcommands.
-        fail_untyped: Whether to raise exception if a required parameter does not have a type.
+        fail_untyped: Whether to raise an exception for parameters that don't have a type:
+            True for the required ones, "all" for all of them, False for none.
         parser_class: The :class:`ArgumentParser` subclass to use.
         **kwargs: Used to instantiate :class:`.ArgumentParser`.
 
@@ -142,7 +149,7 @@ def _add_subcommands(
     config_help: str,
     as_positional: bool,
     return_instance: bool,
-    fail_untyped: bool,
+    fail_untyped: FailUntyped,
 ) -> None:
     subcommands = parser.add_subcommands(required=True)
     for name, component in components.items():
@@ -172,7 +179,7 @@ def _add_component_to_parser(
     parser: ArgumentParser,
     as_positional: bool,
     return_instance: bool,
-    fail_untyped: bool,
+    fail_untyped: FailUntyped,
     config_help: str,
 ):
     kwargs: dict = {"as_positional": as_positional, "fail_untyped": fail_untyped, "sub_configs": True}
diff --git a/jsonargparse/_common.py b/jsonargparse/_common.py
index 16ba2fa..883aa16 100644
--- a/jsonargparse/_common.py
+++ b/jsonargparse/_common.py
@@ -21,9 +21,12 @@ from ._optionals import (
     capture_typing_extension_shadows,
     get_alias_target,
     get_annotated_base_type,
+    get_new_type_supertype,
     is_alias_type,
     is_annotated,
     is_attrs_class,
+    is_literal_string,
+    is_new_type,
     is_pydantic_model,
     typing_extensions_import,
 )
@@ -117,6 +120,163 @@ def parser_context(**kwargs):
             context_var.reset(token)
 
 
+class ImportDenied(ImportError, ValueError):
+    """Raised when an import path given as a value is not allowed.
+
+    Both bases are needed so that the existing handlers report it as a parsing
+    error: subclass specs catch ``ImportError`` and typehint checking catches
+    ``ValueError``.
+    """
+
+
+# Import paths denied by default. Only checked for paths that come from parsed
+# values, i.e. class paths, callables, types and modules given in configs, the
+# command line or environment variables. Paths that come from code, e.g. type
+# annotations and defaults, are never checked. Groups from higher to lower risk.
+# Entries such as posix and _pickle are the C implementations that objects are
+# defined in, e.g. os.system is defined in posix. They are next to the module
+# that exposes them and both are needed, since a pure Python implementation is
+# used when the C one is unavailable.
+default_import_path_denylist = (
+    # Policy self-modification. Naming jsonargparse itself would give a value a
+    # way to change the settings that decide what values are allowed, which is
+    # why it is also not accepted in import_path_allowlist.
+    "jsonargparse",
+    # Command and code execution. Instantiation is the execution, so a class
+    # path plus init_args suffices to run arbitrary code or shell commands.
+    "builtins.eval",
+    "builtins.exec",
+    "builtins.compile",
+    "builtins.__import__",
+    "os",
+    "posix",
+    "nt",
+    "subprocess",
+    "_posixsubprocess",
+    "_winapi",
+    "multiprocessing",
+    "_multiprocessing",
+    "ctypes",
+    "_ctypes",
+    "runpy",
+    "code",
+    "codeop",
+    "pty",
+    "timeit",
+    "pdb",
+    "bdb",
+    "builtins.breakpoint",
+    "trace",
+    "cProfile",
+    "profile",
+    "doctest",
+    # Untrusted deserialization. Loading attacker influenced bytes is execution,
+    # and only a loader plus a file path is needed, not the payload itself.
+    "pickle",
+    "_pickle",
+    "marshal",
+    "shelve",
+    "dbm",
+    # Import machinery and package installation. Resolve or install code by name
+    # at runtime, which would reopen everything the other groups deny.
+    "importlib",
+    "_frozen_importlib",
+    "_frozen_importlib_external",
+    "_imp",
+    "pkgutil",
+    "zipimport",
+    "pydoc",
+    "builtins.help",
+    "unittest",
+    "sys",
+    "site",
+    "pip",
+    "pkg_resources",
+    "setuptools",
+    "distutils",
+    "venv",
+    "ensurepip",
+    "sysconfig",
+    # Callable adapters and reflection. Wrap or synthesize a callable so that the
+    # call happens later in code that receives it, where no type check applies.
+    "functools",
+    "_functools",
+    "operator",
+    "_operator",
+    "inspect",
+    "types",
+    "ast",
+    "py_compile",
+    "compileall",
+    "builtins.getattr",
+    "builtins.setattr",
+    "builtins.delattr",
+    "builtins.vars",
+    "builtins.globals",
+    # Filesystem and process lifetime. Destructive or disruptive instead of
+    # executing, e.g. deleting trees, signals or deferring a call to exit.
+    "shutil",
+    "tempfile",
+    "pathlib",
+    "signal",
+    "_signal",
+    "atexit",
+    "gc",
+    "resource",
+    "faulthandler",
+    "builtins.exit",
+    "builtins.quit",
+    "_sitebuiltins",
+    # File access. Opening a path for writing truncates or creates it, and the
+    # archive and database openers do the same, so only a path is needed to
+    # destroy or plant a file, not any payload. builtins.open and the io classes
+    # are the primitives, the rest wrap them.
+    "builtins.open",
+    "codecs.open",
+    "io",
+    "_io",
+    "fileinput",
+    "mmap",
+    "fcntl",
+    "gzip",
+    "bz2",
+    "lzma",
+    "zipfile",
+    "tarfile",
+    "sqlite3",
+    "_sqlite3",
+    "logging.config",
+    "logging.handlers",
+    "logging.FileHandler",
+    "winreg",
+    # Network and external launch. Exfiltration primitives and launching an
+    # external program with an argument that the config decides. The client and
+    # server modules connect or listen with a destination the config decides.
+    "socket",
+    "_socket",
+    "ssl",
+    "webbrowser",
+    "antigravity",
+    "asyncio",
+    "urllib",
+    "http",
+    "ftplib",
+    "smtplib",
+    "poplib",
+    "imaplib",
+    "nntplib",
+    "telnetlib",
+    "socketserver",
+    "xml",
+    "xmlrpc",
+    "wsgiref",
+)
+
+
+# key that configs may have to point to a JSON Schema, only for editor support, so ignored when parsing
+config_schema_key = "$schema"
+
+
 parsing_settings: dict = {
     "validate_defaults": False,
     "validate_subclass_spec_in_any": False,
@@ -126,9 +286,71 @@ parsing_settings: dict = {
     "stubs_resolver_allow_py_files": False,
     "omegaconf_absolute_to_relative_paths": False,
     "unset_sentinel": None,
+    "import_path_verdicts": {entry: False for entry in default_import_path_denylist},
+    "import_paths_enforced": False,  # v5.0.0: change default to True
 }
 
 
+def get_settings_logger() -> logging.Logger:
+    """Returns the logger for parsing settings, which being global have no parser to take one from."""
+    return parse_logger({"level": "DEBUG"} if debug_mode_active() else False, "set_parsing_settings")
+
+
+def set_import_path_verdicts(denylist: list[str] | None, allowlist: list[str] | None) -> None:
+    """Adds entries to the import path policy, allowlist taking precedence."""
+    logger = get_settings_logger()
+    verdicts = dict(parsing_settings["import_path_verdicts"])
+    for entries, allowed in [(denylist, False), (allowlist, True)]:
+        state = "allowed" if allowed else "denied"
+        for entry in entries or []:
+            if entry == "*" and allowed:
+                raise ValueError("'*' is only accepted in import_path_denylist, to deny all not allowed paths.")
+            if not isinstance(entry, str) or (entry != "*" and not all(p.isidentifier() for p in entry.split("."))):
+                raise ValueError(f"Expected import path entries to be dot import paths or '*', but got {entry!r}.")
+            if allowed and (entry == "jsonargparse" or entry.startswith("jsonargparse.")):
+                raise ValueError(
+                    "Import paths under 'jsonargparse' can't be allowed, since a value that names them "
+                    "would be able to change the import path policy itself."
+                )
+            previous = verdicts.get(entry)
+            verdicts[entry] = allowed
+            if previous is None:
+                logger.debug(f"Import path {entry!r} added as {state}")
+            elif previous == allowed:
+                logger.debug(f"Import path {entry!r} already {state}")
+            else:
+                logger.debug(f"Import path {entry!r} changed to {state}")
+    parsing_settings["import_path_verdicts"] = verdicts
+    parsing_settings["import_paths_enforced"] = True
+
+
+def denying_import_path_entry(path: str) -> str | None:
+    """Returns the most specific entry that denies an import path, if any."""
+    verdicts = get_parsing_setting("import_path_verdicts")
+    parts = path.split(".")
+    for num in range(len(parts), 0, -1):
+        entry = ".".join(parts[:num])
+        if entry in verdicts:
+            return None if verdicts[entry] else entry
+    return "*" if "*" in verdicts else None  # '*' is only accepted as a denylist entry
+
+
+def check_import_path(path: str) -> None:
+    """Fails or warns when an import path given as a value is denied."""
+    entry = denying_import_path_entry(path)
+    if entry is None:
+        return
+    message = (
+        f"Importing '{path}' is not allowed, denied by the {entry!r} entry of the import path denylist. "
+        "Add the import path to import_path_allowlist in set_parsing_settings to allow it."
+    )
+    if get_parsing_setting("import_paths_enforced"):
+        raise ImportDenied(message)
+    from ._deprecated import import_paths_not_enforced
+
+    import_paths_not_enforced(path, message)
+
+
 def get_env_var_bool(name: str) -> bool:
     raw_value = os.getenv(name, "")
     value = raw_value.lower()
@@ -153,6 +375,8 @@ def set_parsing_settings(
     unset_sentinel: bool | None = None,
     subclasses_disabled: list[type | Callable[[type], bool]] | None = None,
     subclasses_enabled: list[type | str] | None = None,
+    import_path_denylist: list[str] | None = None,
+    import_path_allowlist: list[str] | None = None,
 ) -> None:
     """
     Modify global parser settings that affect parser creation and parsing behavior.
@@ -193,8 +417,9 @@ def set_parsing_settings(
             positionals are applied to optionals in the order that they were
             added to the parser. By default, this is ``False``.
         add_print_completion_argument: If ``True``, top-level parsers
-            automatically include ``--print_completion`` argument when
-            ``shtab`` is installed.
+            automatically include a ``--print_completion`` argument. Its
+            accepted values are ``jsonschema`` and, when ``shtab`` is installed,
+            one ``shtab-*`` value per supported shell.
         stubs_resolver_allow_py_files: Whether the stubs resolver should search
             in ``.py`` files in addition to ``.pyi`` files.
         omegaconf_absolute_to_relative_paths: If ``True``, when loading configs
@@ -217,6 +442,17 @@ def set_parsing_settings(
             corresponding function from ``subclasses_disabled``. By default, the
             following disable functions are registered: ``is_pure_dataclass``,
             ``is_pydantic_model``, ``is_attrs_class`` and ``is_final_class``.
+        import_path_denylist: Import paths that a value is not allowed to name,
+            added to the ones denied by default. An entry denies a dot import
+            path and everything under it, e.g. ``os`` also denies ``os.system``.
+            The entry ``*`` denies everything, so that only what the allowlist
+            permits is importable.
+        import_path_allowlist: Import paths that a value is allowed to name,
+            taking precedence over the denylist for the same entry. The most
+            specific entry decides, so ``functools.partial`` here allows only
+            that path out of a denied ``functools``. Paths under ``jsonargparse``
+            are not accepted, since a value that names them would be able to
+            change these settings.
     """
     # validate_defaults
     if isinstance(validate_defaults, bool):
@@ -272,6 +508,9 @@ def set_parsing_settings(
         parsing_settings["unset_sentinel"] = Unset if unset_sentinel else None
     elif unset_sentinel is not None:
         raise ValueError(f"unset_sentinel must be a boolean, but got {unset_sentinel}.")
+    # import paths
+    if import_path_denylist is not None or import_path_allowlist is not None:
+        set_import_path_verdicts(import_path_denylist, import_path_allowlist)
     # subclass behavior
     if subclasses_disabled or subclasses_enabled:
         subclass_type_behavior(
@@ -385,6 +624,14 @@ def get_generic_origins(class_or_tuple):
     return get_generic_origin(class_or_tuple)
 
 
+def get_unsubscripted_alias_origin(typehint):
+    """Origin class of an unsubscripted typing alias, e.g. typing.List -> list, else None."""
+    if isinstance(typehint, type) or hasattr(typehint, "__args__"):
+        return None
+    origin = getattr(typehint, "__origin__", None)
+    return origin if isinstance(origin, type) else None
+
+
 def get_unaliased_type(cls):
     new_cls = cls
     while True:
@@ -393,6 +640,13 @@ def get_unaliased_type(cls):
             new_cls = get_annotated_base_type(new_cls)
         if is_alias_type(new_cls):
             new_cls = get_alias_target(new_cls)
+        if is_new_type(new_cls):
+            new_cls = get_new_type_supertype(new_cls)
+        if is_literal_string(new_cls):
+            new_cls = str
+        origin = get_unsubscripted_alias_origin(new_cls)
+        if origin is not None:
+            new_cls = origin
         if new_cls == cur_cls:
             break
     return cur_cls
diff --git a/jsonargparse/_completions.py b/jsonargparse/_completions.py
index e764780..2987b45 100644
--- a/jsonargparse/_completions.py
+++ b/jsonargparse/_completions.py
@@ -1,5 +1,5 @@
 import argparse
-import inspect
+import json
 import locale
 import os
 import re
@@ -27,11 +27,12 @@ from ._typehints import (
     callable_origin_types,
     get_all_subclass_paths,
     get_callable_return_type,
+    get_help_types,
     get_typed_dict_key_type,
     get_typehint_origin,
     is_single_subclass_or_closed_type,
+    is_structured_value_type,
     is_subclass,
-    is_typed_dict,
     type_to_str,
 )
 from ._util import NoneType, Path, import_object, merge_config, unique
@@ -43,7 +44,7 @@ def handle_completions(parser):
 
 
 def add_print_completion_argument(parser):
-    if getattr(parser, "parent_parser", None) or not find_spec("shtab"):
+    if getattr(parser, "parent_parser", None):
         return
     print_completion_argument = get_parsing_setting("add_print_completion_argument")
     if not print_completion_argument and "--print_shtab" not in parser._option_string_actions:
@@ -128,14 +129,17 @@ class PrintCompletionAction(NonParsingAction):
         default=argparse.SUPPRESS,
         **kwargs,
     ):
-        import shtab
+        choices = ["jsonschema"]
+        if find_spec("shtab"):
+            import shtab
 
+            choices.extend(f"shtab-{shell}" for shell in shtab.SUPPORTED_SHELLS)
         super().__init__(
             option_strings=option_strings,
             dest=dest,
             default=default,
-            choices=[f"shtab-{shell}" for shell in shtab.SUPPORTED_SHELLS],
-            help="Print shell completion script.",
+            choices=choices,
+            help="Print completion script.",
         )
 
     def __call__(self, parser, namespace, completion_type, option_string=None):
@@ -144,11 +148,17 @@ class PrintCompletionAction(NonParsingAction):
 
 
 def get_completion_script(parser, completion_type: str, **kwargs) -> str:
+    if completion_type == "jsonschema":
+        from ._completions_jsonschema import config_jsonschema
+
+        return json.dumps(config_jsonschema(parser), indent=2)  # doesn't modify the parser
     if not completion_type.startswith("shtab-"):
         raise ValueError(f"Unsupported completion_type: {completion_type}.")
     if not find_spec("shtab"):
         raise ValueError(f"shtab package is required for completion type '{completion_type}'.")
-    return get_shtab_script(parser, completion_type[len("shtab-") :], **kwargs)
+    script = get_shtab_script(parser, completion_type[len("shtab-") :], **kwargs)
+    parser._invalidate_by_completion_script()
+    return script
 
 
 def get_shtab_script(parser, shell: str, preambles: list[str] | None = None) -> str:
@@ -265,6 +275,10 @@ bash_compgen_typehint_name = "_jsonargparse_{prog}_compgen_typehint"
 # redraw-current-line, making readline itself redraw once the completion function returns.
 bash_compgen_typehint = """
 [[ $- == *i* ]] && bind '"\\e[0n": redraw-current-line' 2>/dev/null
+# tput gives the message colors when available, ignoring its errors, e.g. not installed or
+# TERM unset, which leaves the colors empty
+%(b)s="$(tput setaf 5 2>/dev/null || true)"
+%(n)s="$(tput sgr0 2>/dev/null || true)"
 %(name)s() {
   local CHOICES="$1" WORD="$2" MESSAGE="$3" REQUIRE_PREFIX="$4" TOTAL="$5"
   local IFS=$'\\n'  # choices may contain spaces, so split matches on newline only
@@ -280,7 +294,7 @@ bash_compgen_typehint = """
   fi
   if [ ${#MATCH[@]} = 0 ]; then
     if [ "$COMP_TYPE" = 63 ]; then
-      printf "%(b)s\\n%%s%%s\\n%(n)s" "$MESSAGE" "$MATCHED" >&2
+      printf "${%(b)s}\\n%%s%%s\\n${%(n)s}" "$MESSAGE" "$MATCHED" >&2
       printf '\\033[5n' >&2
     fi
   else
@@ -288,14 +302,14 @@ bash_compgen_typehint = """
       echo "$match"
     done
     if [ "$COMP_TYPE" = 63 ]; then
-      printf "%(b)s\\n%%s%%s%(n)s" "$MESSAGE" "$MATCHED" >&2
+      printf "${%(b)s}\\n%%s%%s${%(n)s}" "$MESSAGE" "$MATCHED" >&2
     fi
   fi
 }
 """ % {
     "name": bash_compgen_typehint_name,
-    "b": "$(tput setaf 5)",
-    "n": "$(tput sgr0)",
+    "b": "_jsonargparse_{prog}_color_message",
+    "n": "_jsonargparse_{prog}_color_reset",
 }
 
 
@@ -360,11 +374,12 @@ def get_typehint_choices(typehint, prefix, parser, skip, added_subclasses=None)
             choices = add_subactions_and_get_subclass_choices(typehint, prefix, parser, skip, added_subclasses)
             return choices, True, False
 
-        if is_typed_dict(typehint) or (
+        if is_structured_value_type(typehint) or (
             is_single_subclass_or_closed_type(typehint, origin) and is_subclasses_disabled(typehint)
         ):
-            # a dataclass-like type is only inlined as a group when not in a union and a typed
-            # dict never is, so their init args or keys need to be added as options to complete them
+            # a dataclass-like type is only inlined as a group when not in a union and a typed dict
+            # or named tuple never is, so their init args, keys or fields need to be added as
+            # options to complete them
             added_subclasses.add(typehint)
             add_subactions_and_get_subclass_choices(typehint, prefix, parser, skip, added_subclasses, closed_type=True)
             return [], False, True
@@ -398,7 +413,7 @@ def add_subactions_and_get_subclass_choices(
         if isinstance(class_or_path, str):
             choices.append(class_or_path)
         try:
-            cls = import_object(class_or_path) if isinstance(class_or_path, str) else class_or_path
+            cls = import_object(class_or_path, check_path=False) if isinstance(class_or_path, str) else class_or_path
             params = get_signature_parameters(cls, None, parser._logger)
         except Exception as ex:
             parser._logger.debug(f"Unable to get signature parameters for '{name}': {ex}")
@@ -439,14 +454,11 @@ def add_subactions_and_get_subclass_choices(
 
 
 def get_help_class_choices(typehint) -> list[str]:
-    choices = []
-    if get_typehint_origin(typehint) == Union:
-        for subtype in typehint.__args__:
-            # a subscripted generic typed dict is a generic alias instead of a class
-            if inspect.isclass(subtype) or is_typed_dict(subtype):
-                choices.extend(get_help_class_choices(subtype))
-    elif is_typed_dict(typehint):
-        choices = [typehint.__name__]  # typed dicts don't accept a class path, only their name
-    else:
-        choices = get_all_subclass_paths(typehint)
+    choices: list[str] = []
+    for help_type in get_help_types(typehint) or []:
+        if is_structured_value_type(help_type):
+            # a typed dict or named tuple doesn't accept a class path, only its name
+            choices.append(help_type.__name__)
+        else:
+            choices += [p for p in get_all_subclass_paths(help_type) if p not in choices]
     return choices
diff --git a/jsonargparse/_completions_jsonschema.py b/jsonargparse/_completions_jsonschema.py
new file mode 100644
index 0000000..35c48b4
--- /dev/null
+++ b/jsonargparse/_completions_jsonschema.py
@@ -0,0 +1,568 @@
+"""Generation of a JSON Schema that describes the configs accepted by a parser."""
+
+import argparse
+import operator
+import re
+import uuid
+from enum import Enum
+from types import ModuleType
+from typing import Any, Optional, Tuple, Union
+
+from ._actions import ActionConfigFile, ActionYesNo, _ActionConfigLoad, filter_non_parsing_actions
+from ._common import (
+    config_schema_key,
+    get_generic_origin,
+    get_parsing_setting,
+    get_unaliased_type,
+    is_subclass,
+    parser_context,
+)
+from ._jsonschema import ActionJsonSchema
+from ._namespace import Namespace
+from ._optionals import get_doc_short_description
+from ._required import iter_required_keys, restore_suppressed_required
+from ._subcommands import ActionSubCommands
+from ._typehints import (
+    ActionTypeHint,
+    callable_origin_types,
+    get_all_subclass_paths,
+    get_callable_return_type,
+    get_namedtuple_annotations,
+    get_typed_dict_annotations,
+    get_typed_dict_required_keys,
+    get_typehint_origin,
+    is_namedtuple,
+    is_single_subclass_or_closed_type,
+    is_single_subclass_type,
+    literal_types,
+    mapping_origin_types,
+    sequence_origin_types,
+    tuple_set_origin_types,
+    typed_dict_key_qualifiers,
+    typed_dict_meta_types,
+)
+from ._util import NoneType, get_import_path, import_object
+from .typing import get_registered_type
+
+schema_uri = "https://json-schema.org/draft/2020-12/schema"
+
+config_schema_key_schema = {
+    "type": "string",
+    "format": "uri-reference",
+    "description": (
+        "Location of the JSON Schema that describes this config, so that editors give validation and "
+        "autocompletion for it. Ignored when the config is parsed."
+    ),
+}
+
+subcommand_description = (
+    "Name of the subcommand to run. It can be omitted, in which case it is the only subcommand block "
+    "present in the config, or can be given as a command line argument."
+)
+
+basic_type_schemas = {
+    bool: {"type": "boolean"},
+    int: {"type": "integer"},
+    float: {"type": "number"},
+    str: {"type": "string"},
+    NoneType: {"type": "null"},
+    dict: {"type": "object"},
+    list: {"type": "array"},
+    ModuleType: {"type": "string"},
+}
+
+uuid_schema = {
+    "type": "string",
+    "format": "uuid",
+    "pattern": "^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$",
+}
+
+restriction_keywords = {
+    operator.gt: "exclusiveMinimum",
+    operator.ge: "minimum",
+    operator.lt: "exclusiveMaximum",
+    operator.le: "maximum",
+    operator.eq: "const",
+}
+
+tuple_origin_types = {Tuple, tuple}
+set_origin_types = tuple_set_origin_types - tuple_origin_types
+
+
+def config_jsonschema(parser) -> dict:
+    """Returns a JSON Schema that describes the configs accepted by the given parser."""
+    return ParserJsonschema().generate(parser)
+
+
+def new_object(description: Optional[str] = None, schema_key: bool = True) -> dict:
+    """A config object, which accepts the schema key unless it describes a value, e.g. a typed dict."""
+    schema: dict = {"type": "object", "additionalProperties": False}
+    if description:
+        schema["description"] = description
+    schema["properties"] = {config_schema_key: dict(config_schema_key_schema)} if schema_key else {}
+    return schema
+
+
+def add_required(schema: dict, key: str) -> None:
+    required = schema.setdefault("required", [])
+    if key not in required:
+        required.append(key)
+
+
+def json_value(value):
+    """Converts a default value into its json representation."""
+    if isinstance(value, Namespace):
+        return json_value(value.as_dict())
+    if isinstance(value, dict):
+        return {str(k): json_value(v) for k, v in value.items()}
+    if isinstance(value, (list, tuple)):
+        return [json_value(v) for v in value]
+    if isinstance(value, set):
+        return [json_value(v) for v in sorted(value, key=str)]
+    if isinstance(value, Enum):
+        return value.name
+    if isinstance(value, (str, int, float, bool)) or value is None:
+        return value
+    registered = get_registered_type(type(value))
+    if registered:  # the same serialization that dump gives, e.g. a path as its string
+        return json_value(registered.serializer(value))
+    return str(value)
+
+
+def is_type_only(schema: dict) -> bool:
+    return set(schema) == {"type"} and isinstance(schema["type"], str)
+
+
+unvalidated_schemas: list = [{}, {"type": "object"}]
+
+
+def is_shape_constrained(schema) -> bool:
+    """Whether a schema constrains the shape of an object, i.e. tells apart known from unknown keys."""
+    if isinstance(schema, dict):
+        if "$ref" in schema or "properties" in schema:
+            return True
+        return any(is_shape_constrained(value) for value in schema.values())
+    if isinstance(schema, list):
+        return any(is_shape_constrained(item) for item in schema)
+    return False
+
+
+def anyof_schema(schemas: list) -> dict:
+    """Combines subschemas, merging those that only constrain the type."""
+    unique: list = []
+    for schema in schemas:
+        if schema not in unique:
+            unique.append(schema)
+    if any(is_shape_constrained(s) for s in unique):
+        # A subschema that accepts any object would make mistakes in the keys of the shape constrained
+        # ones go unnoticed, which is more valuable than accepting exactly what the parser accepts.
+        unique = [s for s in unique if s not in unvalidated_schemas]
+    types = [s["type"] for s in unique if is_type_only(s)]
+    combined = [s for s in unique if not is_type_only(s) and s != {}]
+    if types:
+        combined.insert(0, {"type": types[0] if len(types) == 1 else types})
+    if {} in unique:
+        # An unconstrained subschema, e.g. from an Any subtype, already accepts anything. Still, the
+        # other subschemas are kept, so that tools have something to describe and complete against.
+        combined.append({})
+    if len(combined) == 1:
+        return combined[0]
+    return {"anyOf": combined}
+
+
+def collect_ref_names(schema) -> set:
+    """Returns the names of the definitions that a schema references."""
+    names = set()
+    if isinstance(schema, dict):
+        if "$ref" in schema:
+            names.add(schema["$ref"].rsplit("/", 1)[-1])
+        for value in schema.values():
+            names |= collect_ref_names(value)
+    elif isinstance(schema, list):
+        for item in schema:
+            names |= collect_ref_names(item)
+    return names
+
+
+def get_action_description(action) -> Optional[str]:
+    help_string = getattr(action, "help", None)
+    if not help_string or help_string == argparse.SUPPRESS:
+        return None
+    if "%(" in help_string:
+        params = {k: v for k, v in vars(action).items() if v is not argparse.SUPPRESS}
+        params["default"] = json_value(params.get("default"))
+        try:
+            help_string = help_string % params
+        except (KeyError, TypeError, ValueError):
+            # Keep the original help text if interpolation fails
+            pass
+    return help_string
+
+
+argparse_action_schemas = {
+    argparse._StoreTrueAction: {"type": "boolean"},
+    argparse._StoreFalseAction: {"type": "boolean"},
+    argparse._CountAction: {"type": "integer"},
+}
+
+const_action_types = (argparse._StoreConstAction, argparse._AppendConstAction)
+append_action_types = (argparse._AppendAction, argparse._AppendConstAction)
+
+
+def is_const_action(action) -> bool:
+    """Whether an action sets a fixed value, excluding the boolean flags which have their own schema."""
+    return isinstance(action, const_action_types) and not isinstance(
+        action, (argparse._StoreTrueAction, argparse._StoreFalseAction)
+    )
+
+
+def is_append_action(action) -> bool:
+    # extend adds the items of each value to the list, so its schema already is the list
+    return isinstance(action, append_action_types) and not isinstance(action, argparse._ExtendAction)
+
+
+def get_dest_consts(parser) -> dict:
+    """Returns the values that const actions can set, grouped by dest since several of them can share one."""
+    unset_sentinel = get_parsing_setting("unset_sentinel")
+    consts: dict = {}
+    for action in filter_non_parsing_actions(parser._actions):
+        if not is_const_action(action):
+            continue
+        values = consts.setdefault(action.dest, [])
+        candidates = [action.const]
+        if isinstance(action, argparse._StoreConstAction):
+            candidates.append(action.default)  # not giving the option leaves the default, which is also a valid value
+        for value in candidates:
+            if value is not unset_sentinel and value is not argparse.SUPPRESS and value not in values:
+                values.append(value)
+    return consts
+
+
+def registered_type_schema(typehint, registered) -> dict:
+    # types registered with a serializer that is a basic type are dumped as that type, e.g. Decimal as float
+    schema = dict(basic_type_schemas.get(registered.serializer, {"type": "string"}))
+    restrictions = getattr(typehint, "_restrictions", None)
+    if restrictions and getattr(typehint, "_join", "and") == "and":
+        for comparison, reference in restrictions:
+            keyword = restriction_keywords.get(comparison)
+            if keyword:
+                schema[keyword] = reference
+    elif getattr(typehint, "_regex", None) is not None:
+        schema["pattern"] = typehint._regex.pattern
+    return schema
+
+
+def value_type_schema(value_type) -> dict:
+    """Schema for the type given to add_argument, for actions that don't have a type hint."""
+    if value_type in basic_type_schemas:
+        return dict(basic_type_schemas[value_type])
+    registered = get_registered_type(value_type)
+    if registered:
+        return registered_type_schema(value_type, registered)
+    return {}
+
+
+class ParserJsonschema:
+    """Builds a JSON Schema from a parser, keeping shared subschemas in ``$defs``."""
+
+    def __init__(self):
+        self.defs: dict = {}
+        self.def_types: dict = {}
+
+    def generate(self, parser) -> dict:
+        schema = new_object(parser.description)
+        with restore_suppressed_required(), parser_context(parent_parser=parser):
+            self.add_properties(parser, schema)
+        defs = self.reachable_defs(schema)
+        if defs:
+            schema["$defs"] = defs
+        return {"$schema": schema_uri, **schema}
+
+    def reachable_defs(self, schema: dict) -> dict:
+        """Discards definitions created for subschemas that ended up not being used."""
+        reachable: set = set()
+        pending = collect_ref_names(schema)
+        while pending:
+            name = pending.pop()
+            if name not in reachable:
+                reachable.add(name)
+                pending |= collect_ref_names(self.defs.get(name, {}))
+        return {name: definition for name, definition in self.defs.items() if name in reachable}
+
+    # properties
+
+    def add_properties(self, parser, schema: dict) -> None:
+        required_keys = set(iter_required_keys(parser))
+        descriptions = {name: group.title for name, group in parser.groups.items() if group.title}
+        consts = get_dest_consts(parser)
+        for action in filter_non_parsing_actions(parser._actions):
+            if isinstance(action, (ActionConfigFile, _ActionConfigLoad)):
+                continue
+            if isinstance(action, ActionSubCommands):
+                self.add_subcommands(action, schema)
+                continue
+            required = action.dest in required_keys
+            action_schema = self.action_schema(action, required, consts.get(action.dest))
+            self.set_dest(schema, action.dest, action_schema, required, descriptions)
+
+    def set_dest(self, schema: dict, dest: str, dest_schema: dict, required: bool, descriptions: dict) -> None:
+        keys = dest.split(".")
+        node = schema
+        for num, key in enumerate(keys[:-1]):
+            properties = node.setdefault("properties", {})
+            if properties.get(key, {}).get("type") != "object":
+                properties[key] = new_object(descriptions.get(".".join(keys[: num + 1])))
+            if required:
+                add_required(node, key)
+            node = properties[key]
+        properties = node.setdefault("properties", {})
+        properties[keys[-1]] = dest_schema
+        if required:
+            add_required(node, keys[-1])
+
+    def add_subcommands(self, action, schema: dict) -> None:
+        # the subcommand key is never required: it is implied when the config has a single subcommand
+        # block, and when there are several the chosen one can be given as a command line argument
+        names = list(action._name_parser_map.keys())
+        properties = schema.setdefault("properties", {})
+        properties[action.dest] = {"enum": names, "description": subcommand_description}
+        for name, subparser in action._name_parser_map.items():
+            subcommand_schema = new_object(subparser.description)
+            self.add_properties(subparser, subcommand_schema)
+            properties[name] = subcommand_schema
+            if subcommand_schema.get("required"):  # only then is giving the subcommand key unavoidable
+                schema.setdefault("allOf", []).append(
+                    {
+                        "if": {"properties": {action.dest: {"const": name}}, "required": [action.dest]},
+                        "then": {"required": [name]},
+                    }
+                )
+
+    # actions
+
+    def action_schema(self, action, required: bool, consts: Optional[list]) -> dict:
+        schema: dict = self.action_type_schema(action, consts)
+        if action.nargs in {"+", "*"}:
+            schema = {"type": "array", "items": schema}
+            if action.nargs == "+":
+                schema["minItems"] = 1
+        elif isinstance(action.nargs, int) and action.nargs > 1:
+            schema = {"type": "array", "items": schema, "minItems": action.nargs, "maxItems": action.nargs}
+        if is_append_action(action):  # one value is collected into the list per occurrence of the option
+            schema = {"type": "array", "items": schema}
+        description = get_action_description(action)
+        if description:
+            schema["description"] = description
+        # a suppressed default leaves no key and an unset one is not a value, so neither is a default to describe
+        default = getattr(action, "default", None)
+        unset_sentinel = get_parsing_setting("unset_sentinel")
+        describe = not required and default is not argparse.SUPPRESS and default is not unset_sentinel
+        if describe and (default is not None or self.allows_null(schema)):
+            schema["default"] = json_value(default)
+        return schema
+
+    def action_type_schema(self, action, consts: Optional[list]) -> dict:
+        if action.choices:
+            return {"enum": [json_value(choice) for choice in action.choices]}
+        if isinstance(action, ActionTypeHint):
+            return self.typehint_schema(action._typehint, action)
+        if isinstance(action, ActionJsonSchema):
+            return dict(action._validator.schema)
+        if isinstance(action, ActionYesNo):
+            return {"type": "boolean"}
+        for action_type, schema in argparse_action_schemas.items():
+            if isinstance(action, action_type):
+                return dict(schema)
+        if consts and is_const_action(action):
+            return {"enum": [json_value(const) for const in consts]}
+        return value_type_schema(action.type)
+
+    def allows_null(self, schema: dict) -> bool:
+        if "$ref" in schema:
+            return self.allows_null(self.defs.get(schema["$ref"].rsplit("/", 1)[-1], {}))
+        if "anyOf" in schema:
+            return any(self.allows_null(s) for s in schema["anyOf"])
+        if "enum" in schema:
+            return None in schema["enum"]
+        schema_type = schema.get("type")
+        if schema_type is None:
+            return True
+        return schema_type == "null" or (isinstance(schema_type, list) and "null" in schema_type)
+
+    # type hints
+
+    def typehint_schema(self, typehint, action) -> dict:
+        typehint = get_unaliased_type(typehint)
+        origin = get_typehint_origin(typehint)
+        root = origin if origin is not None else typehint  # unsubscripted generics, e.g. list instead of list[int]
+
+        if typehint in {Any, object}:
+            return {}
+        if origin in typed_dict_key_qualifiers:  # requiredness and mutability come from the TypedDict
+            return self.typehint_schema(typehint.__args__[0], action)
+        if typehint is uuid.UUID:
+            return dict(uuid_schema)
+        if typehint in basic_type_schemas:
+            return dict(basic_type_schemas[typehint])
+        registered = get_registered_type(typehint)
+        if registered:
+            return registered_type_schema(typehint, registered)
+        if is_subclass(typehint, Enum):
+            return {"enum": list(typehint.__members__)}
+        if type(typehint) in typed_dict_meta_types:
+            return self.typed_dict_schema(typehint, action)
+        if is_namedtuple(typehint):
+            return self.namedtuple_schema(typehint, action)
+        if root in literal_types:
+            return {"enum": [json_value(arg) for arg in typehint.__args__]}
+        if origin is Union:
+            return anyof_schema([self.typehint_schema(a, action) for a in typehint.__args__])
+        if root is type:
+            return {"type": "string"}
+        if root in callable_origin_types:
+            return self.callable_schema(typehint, action)
+        if root in tuple_origin_types:
+            return self.tuple_schema(typehint, action)
+        if root in set_origin_types:
+            return self.items_schema(typehint, action, {"type": "array", "uniqueItems": True})
+        if root in sequence_origin_types:
+            return self.items_schema(typehint, action, {"type": "array"})
+        if root in mapping_origin_types:
+            args: tuple = getattr(typehint, "__args__", ())
+            if len(args) == 2:
+                values_schema = self.typehint_schema(args[1], action)
+                if values_schema:
+                    return {"type": "object", "additionalProperties": values_schema}
+            return {"type": "object"}
+        if is_single_subclass_type(typehint, origin):
+            return self.class_ref(typehint, action, subclass=True)
+        if is_single_subclass_or_closed_type(typehint, origin):
+            return self.class_ref(typehint, action, subclass=False)
+        return {}
+
+    def items_schema(self, typehint, action, schema: dict) -> dict:
+        args = getattr(typehint, "__args__", ())
+        if args:
+            items = self.typehint_schema(args[0], action)
+            if items:
+                schema["items"] = items
+        return schema
+
+    def tuple_schema(self, typehint, action) -> dict:
+        args = getattr(typehint, "__args__", ())
+        if not args:
+            return {"type": "array"}
+        if len(args) == 2 and args[1] is Ellipsis:
+            return self.items_schema(typehint, action, {"type": "array"})
+        prefix_items = [self.typehint_schema(a, action) for a in args]
+        return {
+            "type": "array",
+            "prefixItems": prefix_items,
+            "items": False,
+            "minItems": len(prefix_items),
+        }
+
+    def callable_schema(self, typehint, action) -> dict:
+        schemas = [{"type": "string"}]
+        return_type = get_callable_return_type(typehint)
+        if return_type and is_single_subclass_type(return_type, get_typehint_origin(return_type)):
+            schemas.append(self.class_ref(return_type, action, subclass=True))
+        return anyof_schema(schemas)
+
+    def typed_dict_schema(self, typehint, action) -> dict:
+        annotations = get_typed_dict_annotations(typehint)
+        required_keys = get_typed_dict_required_keys(typehint, annotations)
+        schema = new_object(get_doc_short_description(typehint), schema_key=False)
+        for key, annotation in annotations.items():
+            schema["properties"][key] = self.typehint_schema(annotation, action)
+            if key in required_keys:
+                add_required(schema, key)
+        return schema
+
+    def namedtuple_schema(self, typehint, action) -> dict:
+        """Describes both forms accepted for a NamedTuple: an object of fields or an array of values."""
+        annotations = get_namedtuple_annotations(typehint)
+        defaults = typehint._field_defaults
+        obj_schema = new_object(get_doc_short_description(typehint), schema_key=False)
+        for field, annotation in annotations.items():
+            obj_schema["properties"][field] = self.typehint_schema(annotation, action)
+            if field not in defaults:
+                add_required(obj_schema, field)
+        array_schema = {
+            "type": "array",
+            "prefixItems": [obj_schema["properties"][f] for f in annotations],
+            "items": False,
+            "minItems": len(annotations) - len(defaults),
+        }
+        return anyof_schema([obj_schema, array_schema])
+
+    # classes
+
+    def class_ref(self, class_type, action, subclass: bool) -> dict:
+        class_type = get_generic_origin(class_type)
+        name = self.def_name(class_type)
+        if name not in self.defs:
+            self.defs[name] = {}  # placeholder, so that recursive types resolve to the same $ref
+            if subclass:
+                definition = self.subclass_def(class_type, action)
+            else:
+                definition = self.class_parser_schema(class_type, action, get_doc_short_description(class_type))
+            self.defs[name].update(definition)
+        return {"$ref": f"#/$defs/{name}"}
+
+    def def_name(self, class_type) -> str:
+        name = class_type.__name__
+        if self.def_types.get(name, class_type) is not class_type:  # a different class with the same name
+            name = re.sub(r"\W+", "_", str(get_import_path(class_type)))
+        self.def_types.setdefault(name, class_type)
+        return name
+
+    def subclass_def(self, class_type, action) -> dict:
+        """Describes all forms accepted for a subclass: a class path string or a subclass spec."""
+        class_paths = get_all_subclass_paths(class_type)
+        schemas: list = [{"type": "string"}]  # a class path or a path to a sub-config file
+        if class_paths:
+            # an object that accepts any class_path would keep tools from suggesting and validating the known ones
+            schemas += [self.class_path_schema(path, action) for path in class_paths]
+        else:  # no known subclass, so any class path is accepted without describing its init args
+            schemas.append(self.unknown_class_path_schema())
+        return anyof_schema(schemas)
+
+    def class_path_schema(self, class_path: str, action) -> dict:
+        schema = new_object(get_doc_short_description(import_object(class_path)))
+        init_args_schema = self.class_parser_schema(class_path, action)
+        schema["properties"].update(
+            {
+                "class_path": {"const": class_path},
+                "init_args": init_args_schema,
+                "dict_kwargs": {"type": "object"},
+            }
+        )
+        # init_args can only be omitted when none of the init parameters is required
+        schema["required"] = ["class_path"] + (["init_args"] if init_args_schema.get("required") else [])
+        return schema
+
+    def unknown_class_path_schema(self) -> dict:
+        """Accepts subclasses whose module is not imported, without describing their init args."""
+        schema = new_object()
+        schema["properties"].update(
+            {
+                "class_path": {"type": "string"},
+                "init_args": {"type": "object"},
+                "dict_kwargs": {"type": "object"},
+            }
+        )
+        schema["required"] = ["class_path"]
+        return schema
+
+    def class_parser_schema(self, class_type, action, description: Optional[str] = None) -> dict:
+        sub_add_kwargs = dict(getattr(action, "sub_add_kwargs", None) or {})
+        sub_add_kwargs.pop("linked_targets", None)
+        try:
+            class_parser = ActionTypeHint.get_class_parser(class_type, sub_add_kwargs=sub_add_kwargs)
+        except Exception as ex:
+            action.logger.debug(f"Unable to get schema for init args of '{class_type}': {ex}")
+            return {"type": "object"}
+        schema = new_object(description)
+        self.add_properties(class_parser, schema)
+        return schema
diff --git a/jsonargparse/_core.py b/jsonargparse/_core.py
index 5553dda..0511584 100644
--- a/jsonargparse/_core.py
+++ b/jsonargparse/_core.py
@@ -23,6 +23,7 @@ from ._actions import (
     previous_config,
 )
 from ._common import (
+    config_schema_key,
     debug_mode_active,
     get_optionals_as_positionals_actions,
     get_parsing_setting,
@@ -1149,10 +1150,8 @@ class ArgumentParser(ParserDeprecations, ActionsContainer, argparse.ArgumentPars
                     setattr(self, name, self._raise_invalidated_by_completion_script)
 
     def get_completion_script(self, completion_type: str, **kwargs) -> str:
-        """Returns shell completion script for a completion type."""
-        completion_script = get_completion_script_internal(self, completion_type, **kwargs)
-        self._invalidate_by_completion_script()
-        return completion_script
+        """Returns a shell completion script or a JSON Schema for a completion type."""
+        return get_completion_script_internal(self, completion_type, **kwargs)
 
     ## Other methods ##
 
@@ -1378,6 +1377,10 @@ class ArgumentParser(ParserDeprecations, ActionsContainer, argparse.ArgumentPars
 
             num += 1
 
+            if action is None and key.rsplit(".", 1)[-1] == config_schema_key:
+                cfg.pop(key)  # only meant for editors, see completion type jsonschema
+                continue
+
             if action is None or isinstance(action, ActionSubCommands):
                 value = cfg[key]
                 if isinstance(value, dict):
diff --git a/jsonargparse/_deprecated.py b/jsonargparse/_deprecated.py
index 6dbd433..3105ef2 100644
--- a/jsonargparse/_deprecated.py
+++ b/jsonargparse/_deprecated.py
@@ -1090,6 +1090,23 @@ def unset_instantiate_subclass_spec_in_any() -> bool:
     return True
 
 
+def import_paths_not_enforced(path: str, message: str) -> None:
+    """Warns instead of failing when an import path given as a value is denied.
+
+    Remove in v5.0.0, changing the default of the ``import_paths_enforced``
+    setting from ``False`` to ``True``, and thus making
+    ``_common.check_import_path`` always raise.
+    """
+    deprecation_warning(
+        f"import_path_denied:{path}",
+        f"""
+        {message} Currently this only warns, but from v5.0.0 it will fail. To get the future
+        behavior now and silence this warning, call set_parsing_settings with
+        import_path_denylist and/or import_path_allowlist.
+        """,
+    )
+
+
 def renamed_parameter_warning(renames: dict[str, str], stacklevel: int = 1):
 
     def decorator(func):
diff --git a/jsonargparse/_namespace.py b/jsonargparse/_namespace.py
index 25e89ca..90af3dd 100644
--- a/jsonargparse/_namespace.py
+++ b/jsonargparse/_namespace.py
@@ -169,16 +169,7 @@ class Namespace(argparse.Namespace):
 
     def as_dict(self) -> dict[str, Any]:
         """Converts the nested namespaces into nested dictionaries."""
-        dic = {}
-        for key, val in vars(self).items():
-            if isinstance(val, Namespace):
-                val = val.as_dict()
-            elif isinstance(val, dict) and val != {} and all(isinstance(v, Namespace) for v in val.values()):
-                val = {k: v.as_dict() for k, v in val.items()}
-            elif isinstance(val, list) and val != [] and all(isinstance(v, Namespace) for v in val):
-                val = [v.as_dict() for v in val]
-            dic[del_clash_mark(key)] = val
-        return dic
+        return {del_clash_mark(key): _value_as_dict(val) for key, val in vars(self).items()}
 
     def as_flat(self) -> argparse.Namespace:
         """Converts the nested namespaces into a single argparse flat namespace."""
@@ -260,6 +251,17 @@ clash_names: set[str] = set(dir(Namespace))
 clash_mark = "\u200b"
 
 
+def _value_as_dict(val):
+    """Converts the namespaces nested in a value into dictionaries, including in containers."""
+    if isinstance(val, Namespace):
+        return val.as_dict()
+    if isinstance(val, dict):
+        return {k: _value_as_dict(v) for k, v in val.items()}
+    if isinstance(val, list):
+        return [_value_as_dict(v) for v in val]
+    return val
+
+
 def add_clash_mark(key: str) -> str:
     if key in clash_names:
         key = clash_mark + key
diff --git a/jsonargparse/_optionals.py b/jsonargparse/_optionals.py
index 1328875..d8e6bce 100644
--- a/jsonargparse/_optionals.py
+++ b/jsonargparse/_optionals.py
@@ -413,14 +413,62 @@ else:
     typing_type_alias_type = None
 
 
-def is_alias_type(typehint: Any) -> bool:
-    return (type_alias_type and isinstance(typehint, type_alias_type)) or (
-        typing_type_alias_type and isinstance(typehint, typing_type_alias_type)  # type: ignore[truthy-function]
+def _is_alias_type(typehint: Any) -> bool:
+    return bool(
+        (type_alias_type and isinstance(typehint, type_alias_type))
+        or (typing_type_alias_type and isinstance(typehint, typing_type_alias_type))  # type: ignore[truthy-function]
     )
 
 
-def get_alias_target(typehint: type) -> bool:
-    return typehint.__value__  # type: ignore[attr-defined]
+def is_alias_type(typehint: Any) -> bool:
+    """Whether a type hint is a TypeAliasType, including a subscripted generic one.
+
+    A subscripted generic alias, e.g. ``Alias[int]`` for ``type Alias[T] = list[T]``,
+    is a generic alias whose origin is the TypeAliasType.
+    """
+    return _is_alias_type(typehint) or _is_alias_type(getattr(typehint, "__origin__", None))
+
+
+def get_alias_target(typehint: Any) -> Any:
+    """Returns what an alias stands for, with the type parameters of a generic alias resolved.
+
+    A subscripted generic alias substitutes its type parameters with the types that
+    it is subscripted with. An unsubscripted one replaces them by what they stand
+    for, i.e. their default, constraints or bound, the same as any other TypeVar.
+    """
+    alias = typehint if _is_alias_type(typehint) else typehint.__origin__
+    target = alias.__value__
+    type_params = getattr(alias, "__type_params__", None)
+    if not type_params:
+        return target
+    from ._typehints import replace_type_vars, substitute_type_vars
+
+    args = getattr(typehint, "__args__", None) or ()
+    return replace_type_vars(substitute_type_vars(target, dict(zip(type_params, args))))
+
+
+def is_new_type(typehint: Any) -> bool:
+    """Whether a type hint is a ``NewType``, which stands for its supertype."""
+    # NewType is a class since python 3.10, thus an instance check identifies one
+    return isinstance(typehint, __import__("typing").NewType)
+
+
+def get_new_type_supertype(typehint: Any) -> Any:
+    """Returns the type that a ``NewType`` stands for, i.e. the second argument given to it."""
+    return typehint.__supertype__
+
+
+LiteralString = typing_extensions_import("LiteralString")
+literal_string_types = {LiteralString}
+capture_typing_extension_shadows(LiteralString, "LiteralString", literal_string_types)
+
+
+def is_literal_string(typehint: Any) -> bool:
+    """Whether a type hint is ``LiteralString``, which stands for ``str`` at runtime.
+
+    Compared by identity, since a special form is not necessarily hashable.
+    """
+    return any(typehint is literal_string for literal_string in literal_string_types)
 
 
 def get_pydantic_support() -> int:
diff --git a/jsonargparse/_parameter_resolvers.py b/jsonargparse/_parameter_resolvers.py
index ac483b3..13a083f 100644
--- a/jsonargparse/_parameter_resolvers.py
+++ b/jsonargparse/_parameter_resolvers.py
@@ -331,6 +331,7 @@ def get_typed_dict_params(typed_dict, logger=None, **param_kwargs) -> ParamList:
         get_typed_dict_annotations,
         get_typed_dict_required_keys,
         not_required_types,
+        strip_read_only,
     )
 
     annotations = get_typed_dict_annotations(typed_dict, logger)
@@ -338,7 +339,7 @@ def get_typed_dict_params(typed_dict, logger=None, **param_kwargs) -> ParamList:
     doc_params = parse_docs(typed_dict, None, logger)
     params = []
     for name, annotation in annotations.items():
-        if name not in required_keys and get_typehint_origin(annotation) not in not_required_types:
+        if name not in required_keys and get_typehint_origin(strip_read_only(annotation)) not in not_required_types:
             # Mark optional keys (e.g. from total=False) as NotRequired so that they
             # are added as non-required arguments.
             annotation = NotRequired[annotation]
@@ -355,6 +356,27 @@ def get_typed_dict_params(typed_dict, logger=None, **param_kwargs) -> ParamList:
     return params
 
 
+def get_namedtuple_params(namedtuple, logger=None, **param_kwargs) -> ParamList:
+    """Parameters that correspond to the fields of a NamedTuple."""
+    from ._typehints import get_namedtuple_annotations, get_namedtuple_type
+
+    annotations = get_namedtuple_annotations(namedtuple, logger)
+    namedtuple = get_namedtuple_type(namedtuple)
+    defaults = namedtuple._field_defaults
+    doc_params = parse_docs(namedtuple, None, logger)
+    return [
+        ParamData(
+            name=name,
+            annotation=annotation,
+            default=defaults.get(name, inspect._empty),
+            kind=inspect._ParameterKind.KEYWORD_ONLY,
+            doc=doc_params.get(name),
+            **param_kwargs,
+        )
+        for name, annotation in annotations.items()
+    ]
+
+
 def unpack_typed_dict_kwargs(params: ParamList, kwargs_idx: int, logger=None) -> int:
     kwargs = params[kwargs_idx]
     annotation = kwargs.annotation
@@ -1224,12 +1246,16 @@ def get_signature_parameters(
             the parameters for ``__init__``.
         logger: Useful for debugging. Only logs at ``DEBUG`` level.
     """
-    from ._typehints import is_typed_dict
+    from ._typehints import is_namedtuple, is_typed_dict
 
     logger = parse_logger(logger, "get_signature_parameters")
     if method_or_property is None and is_typed_dict(function_or_class):
         # a typed dict has no signature to inspect, its parameters correspond to its keys
         return get_typed_dict_params(function_or_class, logger, component=function_or_class)
+    if method_or_property is None and is_namedtuple(function_or_class):
+        # the generated __new__ of a named tuple doesn't keep the annotations as written, and a
+        # subscripted generic one has no signature, so its parameters come from its fields
+        return get_namedtuple_params(function_or_class, logger, component=function_or_class)
     get_component_and_parent(function_or_class, method_or_property)  # verify input
     params = None
     for get_parameters in [
diff --git a/jsonargparse/_postponed_annotations.py b/jsonargparse/_postponed_annotations.py
index 689c4f5..9015a38 100644
--- a/jsonargparse/_postponed_annotations.py
+++ b/jsonargparse/_postponed_annotations.py
@@ -4,11 +4,12 @@ import logging
 import sys
 import textwrap
 from dataclasses import is_dataclass
+from enum import Enum
 from importlib import import_module
 from types import UnionType
 from typing import Any, ForwardRef, TypeAlias, TypeVar, Union, get_type_hints
 
-from ._typehints import mapping_origin_types, sequence_origin_types, tuple_set_origin_types
+from ._typehints import literal_types, mapping_origin_types, sequence_origin_types, tuple_set_origin_types
 from ._util import get_typehint_origin
 
 _TRIGGER_MODULE_CACHE_MAXSIZE = 1024
@@ -304,11 +305,49 @@ def get_local_vars(owner: Any) -> dict:
     return {key: value for key, value in vars(owner).items() if is_type_like(value)}
 
 
+literal_value_types = (bool, bytes, int, str, Enum)
+
+
+def get_local_literal_values(owner: Any) -> dict:
+    """Returns the names defined in the body of a class whose value is valid as a Literal argument."""
+    if not inspect.isclass(owner):  # None when the method has no owner, i.e. a plain function
+        return {}
+    return {key: value for key, value in vars(owner).items() if isinstance(value, literal_value_types)}
+
+
+def is_literal_ast(node: ast.AST, aliases: dict) -> bool:
+    """Whether an ast node in the position of the value of a subscript is a Literal."""
+    value = None
+    if isinstance(node, ast.Name):
+        value = aliases.get(node.id)
+    elif isinstance(node, ast.Attribute) and isinstance(node.value, ast.Name):
+        value = getattr(aliases.get(node.value.id), node.attr, None)
+    return any(value is literal_type for literal_type in literal_types)
+
+
+def add_literal_value_aliases(arg_ast: ast.AST, aliases: dict, literal_values: dict) -> dict:
+    """Adds to the aliases the class attributes used as arguments of a Literal.
+
+    Strictly a Literal is invalid when its arguments are variables. Still, it is written, e.g.
+    ``Literal[TRAIN_SET, VALIDATION_SET]`` referencing attributes of the class in whose body the
+    method is defined. Since these are values and not types, they are only added for the names in
+    the subscript of a Literal, so that a class attribute never shadows a global in a type position.
+    """
+    names: set[str] = set()
+    if literal_values:
+        for node in ast.walk(arg_ast):
+            if isinstance(node, ast.Subscript) and is_literal_ast(node.value, aliases):
+                names.update(NamesVisitor().find(node.slice))
+    values = {name: literal_values[name] for name in names if name in literal_values}
+    return {**aliases, **values} if values else aliases
+
+
 def get_types(obj: Any, logger: logging.Logger | None = None, parent: Any = None) -> dict:
     global_vars = get_global_vars(obj, logger)
     # Locals are only needed for methods. For a class get_type_hints already uses as locals
     # the namespace of each of the bases that the annotations come from.
-    local_vars = None if inspect.isclass(obj) else get_local_vars(get_owner_class(obj) or parent)
+    owner = None if inspect.isclass(obj) else get_owner_class(obj) or parent
+    local_vars = None if inspect.isclass(obj) else get_local_vars(owner)
     try:
         types = get_type_hints(obj, global_vars, local_vars)
     except Exception as ex1:
@@ -337,11 +376,14 @@ def get_types(obj: Any, logger: logging.Logger | None = None, parent: Any = None
 
     arg_asts = [(a.arg, a.annotation) for a in node.args.args + node.args.kwonlyargs]  # type: ignore[union-attr]
 
+    literal_values = get_local_literal_values(owner)
+
     for name, annotation in arg_asts:
         if annotation and (name not in types or type_requires_eval(types[name])):
+            arg_aliases = add_literal_value_aliases(annotation, aliases, literal_values)
             try:
-                arg_type = get_arg_type(annotation, aliases)
-                types[name] = resolve_forward_refs(arg_type, aliases, logger)
+                arg_type = get_arg_type(annotation, arg_aliases)
+                types[name] = resolve_forward_refs(arg_type, arg_aliases, logger)
             except Exception as ex3:
                 types[name] = ex3
 
diff --git a/jsonargparse/_signatures.py b/jsonargparse/_signatures.py
index 119bc72..eae2b9e 100644
--- a/jsonargparse/_signatures.py
+++ b/jsonargparse/_signatures.py
@@ -6,7 +6,7 @@ import os
 import re
 from argparse import SUPPRESS, ArgumentParser
 from collections.abc import Callable
-from typing import Any, Optional, Union
+from typing import Any, Literal, Optional, Union
 
 from ._actions import _ActionConfigLoad
 from ._common import (
@@ -26,6 +26,7 @@ from ._parameter_resolvers import ParamData, get_parameter_origins, get_signatur
 from ._required import set_required
 from ._typehints import (
     ActionTypeHint,
+    Untyped,
     callable_instances,
     get_subclass_names,
     is_list_pathlike,
@@ -35,7 +36,9 @@ from ._typehints import (
     replace_type_vars,
     replace_unvalidatable_typehints,
     sequence_origin_types,
+    sort_unions_in_typehint,
     strip_required_typehint,
+    type_to_str,
 )
 from ._util import NoneType, get_import_path, get_private_kwargs, get_typehint_origin, iter_to_set_str
 from .typing import _LazyInitBaseClass, register_pydantic_types
@@ -43,6 +46,14 @@ from .typing import _LazyInitBaseClass, register_pydantic_types
 kinds = inspect._ParameterKind
 inspect_empty = inspect._empty
 
+FailUntyped = Union[bool, Literal["all"]]
+fail_untyped_values: tuple = (True, False, "all")
+
+
+def validate_fail_untyped(fail_untyped) -> None:
+    if not any(fail_untyped is value for value in fail_untyped_values):
+        raise ValueError(f"Expected 'fail_untyped' to be True, False or 'all', got: {fail_untyped!r}")
+
 
 class SignatureArguments(LoggerProperty):
     """Methods to add arguments based on signatures to an :class:`ArgumentParser` instance."""
@@ -57,7 +68,7 @@ class SignatureArguments(LoggerProperty):
         default: dict | Namespace | type | None = None,
         skip: set[str | int] | None = None,
         instantiate: bool = True,
-        fail_untyped: bool = True,
+        fail_untyped: FailUntyped = True,
         sub_configs: bool = False,
         **kwargs,
     ) -> list[str]:
@@ -74,7 +85,8 @@ class SignatureArguments(LoggerProperty):
             skip: Names of parameters or number of positionals that should be skipped.
             instantiate: Whether the class group should be instantiated by
                 :meth:`instantiate <.ArgumentParser.instantiate>`.
-            fail_untyped: Whether to raise exception if a required parameter does not have a type.
+            fail_untyped: Whether to raise an exception for parameters that don't have a type:
+                True for the required ones, "all" for all of them, False for none.
             sub_configs: Whether subclass type hints should be loadable from inner config file.
 
         Returns:
@@ -147,7 +159,7 @@ class SignatureArguments(LoggerProperty):
         as_group: bool = True,
         as_positional: bool = False,
         skip: set[str | int] | None = None,
-        fail_untyped: bool = True,
+        fail_untyped: FailUntyped = True,
         sub_configs: bool = False,
     ) -> list[str]:
         """Adds arguments from a class based on its type hints and docstrings.
@@ -161,7 +173,8 @@ class SignatureArguments(LoggerProperty):
             as_group: Whether arguments should be added to a new argument group.
             as_positional: Whether to add required parameters as positional arguments.
             skip: Names of parameters or number of positionals that should be skipped.
-            fail_untyped: Whether to raise exception if a required parameter does not have a type.
+            fail_untyped: Whether to raise an exception for parameters that don't have a type:
+                True for the required ones, "all" for all of them, False for none.
             sub_configs: Whether subclass type hints should be loadable from inner config file.
 
         Returns:
@@ -195,7 +208,7 @@ class SignatureArguments(LoggerProperty):
         as_group: bool = True,
         as_positional: bool = False,
         skip: set[str | int] | None = None,
-        fail_untyped: bool = True,
+        fail_untyped: FailUntyped = True,
         sub_configs: bool = False,
     ) -> list[str]:
         """Adds arguments from a function based on its type hints and docstrings.
@@ -208,7 +221,8 @@ class SignatureArguments(LoggerProperty):
             as_group: Whether arguments should be added to a new argument group.
             as_positional: Whether to add required parameters as positional arguments.
             skip: Names of parameters or number of positionals that should be skipped.
-            fail_untyped: Whether to raise exception if a required parameter does not have a type.
+            fail_untyped: Whether to raise an exception for parameters that don't have a type:
+                True for the required ones, "all" for all of them, False for none.
             sub_configs: Whether subclass type hints should be loadable from inner config file.
 
         Returns:
@@ -245,7 +259,7 @@ class SignatureArguments(LoggerProperty):
         as_group: bool = True,
         as_positional: bool = False,
         skip: set[str | int] | None = None,
-        fail_untyped: bool = True,
+        fail_untyped: FailUntyped = True,
         sub_configs: bool = False,
         instantiate: bool = True,
         linked_targets: set[str] | None = None,
@@ -260,7 +274,8 @@ class SignatureArguments(LoggerProperty):
             as_group: Whether arguments should be added to a new argument group.
             as_positional: Whether to add required parameters as positional arguments.
             skip: Names of parameters or number of positionals that should be skipped.
-            fail_untyped: Whether to raise exception if a required parameter does not have a type.
+            fail_untyped: Whether to raise an exception for parameters that don't have a type:
+                True for the required ones, "all" for all of them, False for none.
             sub_configs: Whether subclass type hints should be loadable from inner config file.
             instantiate: Whether the class group should be instantiated.
 
@@ -268,8 +283,9 @@ class SignatureArguments(LoggerProperty):
             The list of arguments added.
 
         Raises:
-            ValueError: When there are required parameters without at least one valid type.
+            ValueError: When there are parameters without a type that fail_untyped requires to have one.
         """
+        validate_fail_untyped(fail_untyped)
         params = get_signature_parameters(function_or_class, method_name, logger=self.logger)
 
         skip_positionals = [s for s in (skip or []) if isinstance(s, int) and s != 0]
@@ -331,7 +347,7 @@ class SignatureArguments(LoggerProperty):
         param,
         added_args: list[str],
         skip: set[str] | None = None,
-        fail_untyped: bool = True,
+        fail_untyped: FailUntyped = True,
         as_positional: bool = False,
         sub_configs: bool = False,
         instantiate: bool = True,
@@ -342,6 +358,7 @@ class SignatureArguments(LoggerProperty):
         name = param.name
         kind = param.kind
         annotation = param.annotation
+        untyped = annotation == inspect_empty
         src = get_parameter_origins(param.component, param.parent)
         skip_message = f'Skipping parameter "{name}" from "{src}" because of: '
         # Before anything is done with the annotation, so that a type that jsonargparse
@@ -379,6 +396,10 @@ class SignatureArguments(LoggerProperty):
                     default = unset_sentinel if unset_sentinel is not None else None
                 elif get_typehint_origin(annotation) in not_required_types:
                     default = SUPPRESS
+                    self.logger.debug(
+                        f'Parameter "{name}" from "{src}" is NotRequired and does not have a default, '
+                        "so it is not included in the parsed namespace unless given."
+                    )
         # Determine argument characteristics based on parameter kind and default value
         if kind == kinds.POSITIONAL_ONLY:
             is_required = True  # Always required
@@ -396,37 +417,64 @@ class SignatureArguments(LoggerProperty):
             # Checked before linked_targets and fail_untyped adjust is_required, since the wrappers
             # are meant to agree with the requiredness that the signature itself defines.
             annotation = strip_required_typehint(annotation, is_required, f'parameter "{name}" from "{src}"')
-        if not fail_untyped and annotation == inspect_empty:
-            if is_required and os.environ.get("JSONARGPARSE_DEPRECATION_WARNINGS", "").lower() == "all":
+        if is_required and annotation == inspect_empty and fail_untyped is False:
+            if os.environ.get("JSONARGPARSE_DEPRECATION_WARNINGS", "").lower() == "all":
                 deprecation_warning(
                     "fail_untyped_false_required_parameter",
                     "With fail_untyped=False, required parameters without a type annotation are currently "
-                    "set to optional with default None. In v5 the type will be set to Any but the parameter "
-                    "will remain required.",
+                    "set to optional with default None. In v5 the type will be set to Untyped but the "
+                    "parameter will remain required.",
                     stacklevel=4,
                 )
-            annotation = Any
-            default = None if is_required else default
+            annotation = Untyped
+            default = None
             is_required = False
         is_required_link_target = False
         if is_required and linked_targets is not None and name in linked_targets:
             default = None
             is_required = False
             is_required_link_target = True
+            self.logger.debug(
+                f'Parameter "{name}" from "{src}" is the target of a link, so it is not required '
+                "and its value is not taken from the command line."
+            )
         if not is_required and name[0] == "_":
+            self.logger.debug(skip_message + "Name starts with '_' and the parameter is not required.")
             return
         if is_factory_class(default):
             default = param.parent.__dataclass_fields__[name].default_factory()
-        if annotation == inspect_empty and not is_required:
-            annotation = Union[type(default), Any]
+        if annotation == inspect_empty:
+            if fail_untyped == "all":
+                raise ValueError(
+                    "With fail_untyped='all', all parameters must have a supported type."
+                    f" Parameter '{name}' from '{src}' does not specify a type."
+                )
+            if not is_required:
+                # The type of the default is attempted first, so that a value that it accepts is
+                # converted as it would be for a parameter that has the type in its signature.
+                annotation = Union[type(default), Untyped]
         if "help" not in kwargs:
             kwargs["help"] = param.doc
         if not is_required:
             kwargs["default"] = default
             if default is None and not is_optional(annotation, object) and not is_required_link_target:
                 annotation = Optional[annotation]
+                if not untyped and param.default is None:
+                    # only when the default in the signature is what makes the type optional, i.e.
+                    # not when the caller gives the default, as add_subclass_arguments does
+                    self.logger.debug(
+                        f'Parameter "{name}" from "{src}" has None as default, so its type is '
+                        f"changed to {type_to_str(sort_unions_in_typehint(annotation))}."
+                    )
         elif not as_positional or is_non_positional:
             kwargs["required"] = True
+        if untyped and annotation != inspect_empty:
+            # only when the parameter got a type, otherwise fail_untyped raises further below
+            self.logger.debug(
+                f'Parameter "{name}" from "{src}" does not have a type annotation. Added as '
+                f"{type_to_str(sort_unions_in_typehint(annotation))}, thus any value is accepted, "
+                "without validation."
+            )
         is_subclass_typehint = False
         nested_skip: set[str] = set()
         subclasses_disabled = is_subclasses_disabled(annotation)
@@ -489,7 +537,7 @@ class SignatureArguments(LoggerProperty):
                 if nested_skip:
                     action.sub_add_kwargs["skip"] = nested_skip
             added_args.append(dest)
-        elif is_required and fail_untyped:
+        elif is_required and fail_untyped is True:
             raise ValueError(
                 "With fail_untyped=True, all mandatory parameters must have a supported"
                 f" type. Parameter '{name}' from '{src}' does not specify a type."
@@ -613,9 +661,11 @@ class SignatureArguments(LoggerProperty):
                 if config_load_type is None and inspect.isclass(obj):
                     config_load_type = obj
                 group.add_argument("--" + nested_key, action=_ActionConfigLoad(basetype=config_load_type))
-            if inspect.isclass(obj) and nested_key is not None and instantiate:
+            # a subscripted generic is instantiated as its origin class, since the subscript
+            # only says what its type parameters stand for
+            if inspect.isclass(get_generic_origin(obj)) and nested_key is not None and instantiate:
                 group.dest = nested_key.replace("-", "_")
-                group.group_class = obj
+                group.group_class = get_generic_origin(obj)
                 group.instantiate_class = group_instantiate_class
         return group
 
diff --git a/jsonargparse/_stubs_resolver.py b/jsonargparse/_stubs_resolver.py
index 0398c76..04bbae6 100644
--- a/jsonargparse/_stubs_resolver.py
+++ b/jsonargparse/_stubs_resolver.py
@@ -272,5 +272,21 @@ def get_stub_types(params, component, parent, logger) -> dict[str, Any] | None:
                     f"Failed to parse type stub for {component.__qualname__!r} parameter {name!r}", exc_info=ex
                 )
                 if name not in known_params:
-                    types[name] = inspect._empty  # pragma: no cover
+                    types[name] = inspect._empty
     return types
+
+
+def get_stub_return_type(function, logger) -> Any:
+    """Returns the return type of a function from its stub, or None if not found."""
+    if not typeshed_client_support:
+        return None
+    resolver = get_stubs_resolver()
+    stub_import = resolver.get_component_imported_info(function, None)
+    if not stub_import or not stub_import.info.ast.returns:
+        return None
+    try:
+        return get_arg_type(stub_import.info.ast.returns, resolver.get_aliases(stub_import))
+    except Exception as ex:
+        if logger:
+            logger.debug(f"Failed to parse type stub for {function.__qualname__!r} return type", exc_info=ex)
+        return None
diff --git a/jsonargparse/_typehints.py b/jsonargparse/_typehints.py
index b8b5cd7..80831bc 100644
--- a/jsonargparse/_typehints.py
+++ b/jsonargparse/_typehints.py
@@ -57,6 +57,9 @@ from ._actions import (
     remove_actions,
 )
 from ._common import (
+    ImportDenied,
+    check_import_path,
+    config_schema_key,
     get_generic_origin,
     get_parsing_setting,
     get_unaliased_type,
@@ -82,9 +85,12 @@ from ._namespace import Namespace, subclasses_disabled_meta_key
 from ._optionals import (
     capture_typing_extension_shadows,
     get_alias_target,
+    get_new_type_supertype,
     is_alias_type,
     is_annotated,
     is_annotated_validator,
+    is_literal_string,
+    is_new_type,
     typing_extensions_import,
     validate_annotated,
 )
@@ -108,6 +114,7 @@ from ._util import (
 from .typing import _LazyInitBaseClass, get_registered_type, is_pydantic_type
 
 NotRequired = typing_extensions_import("NotRequired")
+ReadOnly = typing_extensions_import("ReadOnly")
 Required = typing_extensions_import("Required")
 _TypedDictMeta = typing_extensions_import("_TypedDictMeta")
 Unpack = typing_extensions_import("Unpack")
@@ -174,6 +181,7 @@ root_types = {
     UnionType,
     GenericAlias,
     NotRequired,
+    ReadOnly,
     Required,
     Unpack,
 }
@@ -230,6 +238,10 @@ required_types = {Required}
 _capture_typing_extension_shadows("Required", root_types, required_types)
 not_required_required_types = not_required_types.union(required_types)
 
+read_only_types = {ReadOnly}
+_capture_typing_extension_shadows("ReadOnly", root_types, read_only_types)
+typed_dict_key_qualifiers = not_required_required_types.union(read_only_types)
+
 typed_dict_types = {TypedDict}
 _capture_typing_extension_shadows("TypedDict", typed_dict_types)
 
@@ -310,12 +322,26 @@ def cached_get_class_parser(*, val_class, sub_add_kwargs, skip_args, parent_pars
     return parser
 
 
+def strip_read_only(typehint):
+    """Removes a top level ReadOnly wrapper, which only marks a TypedDict key as not mutable.
+
+    Nothing is ever written back into a parsed TypedDict, so ReadOnly imposes no
+    restriction and changes neither the type of a key nor its requiredness.
+    """
+    if get_typehint_origin(typehint) in read_only_types:
+        assert len(typehint.__args__) == 1, "ReadOnly requires a single type argument"
+        return typehint.__args__[0]
+    return typehint
+
+
 def strip_required_typehint(typehint, is_required: bool, source: str):
-    """Removes a top level Required/NotRequired wrapper, failing if it disagrees with the requiredness.
+    """Removes top level Required/NotRequired and ReadOnly wrappers, checking the requiredness.
 
-    The requiredness of an argument is already given by the argument itself, thus the wrappers are
-    only accepted as a redundant specification and not included in the type shown in the help.
+    The requiredness of an argument is already given by the argument itself, thus Required and
+    NotRequired are only accepted as a redundant specification, failing when they disagree, and
+    neither they nor ReadOnly are included in the type shown in the help.
     """
+    typehint = strip_read_only(typehint)
     typehint_origin = get_typehint_origin(typehint)
     if typehint_origin not in not_required_required_types:
         return typehint
@@ -328,7 +354,7 @@ def strip_required_typehint(typehint, is_required: bool, source: str):
             f"argument is {'required' if expect_required else 'not required'}."
         )
     assert len(typehint.__args__) == 1, "(Not)Required requires a single type argument"
-    return typehint.__args__[0]
+    return strip_read_only(typehint.__args__[0])
 
 
 class ActionTypeHint(Action):
@@ -389,14 +415,22 @@ class ActionTypeHint(Action):
         elif is_module_type(self._typehint) and isinstance(default, ModuleType):
             default = default.__name__
         elif is_callable_type(self._typehint) and callable(default) and not inspect.isclass(default):
-            default = get_import_path(default)
+            try:
+                default = object_path_serializer(default)
+            except ValueError:
+                # kept as is when it can't be imported back, e.g. a closure, so that dump warns
+                pass
         elif ActionTypeHint.is_return_subclass_typehint(self._typehint) and inspect.isclass(default):
             default = {"class_path": get_import_path(default)}
         elif is_subclass_type and not allow_default_instance.get():
             from ._parameter_resolvers import UnknownDefault
 
             default_type = type(default)
-            if not is_subclass(default_type, UnknownDefault) and self.is_subclass_typehint(default_type):
+            if (
+                not is_subclass(default_type, UnknownDefault)
+                and self.is_subclass_typehint(default_type)
+                and not any(implements_protocol(default, t) for t in get_subclass_types(self._typehint) or ())
+            ):
                 raise ValueError("Subclass types require as default either a dict with class_path or a lazy instance.")
         return default
 
@@ -435,6 +469,7 @@ class ActionTypeHint(Action):
             or is_subclass(typehint, Enum)
             or is_subclasses_disabled(typehint)
             or is_typed_dict(typehint)
+            or is_namedtuple(typehint)
             or ActionTypeHint.is_subclass_typehint(typehint)
         )
         if full and supported:
@@ -788,14 +823,9 @@ class ActionTypeHint(Action):
 
     def extra_help(self):
         extra = ""
-        typehint = get_optional_arg(self._typehint)
-        typehint = get_callable_return_type(typehint) or typehint
-        if get_typehint_origin(typehint) is type:
-            typehint = typehint.__args__[0]
-        if self.is_subclass_typehint(typehint, all_subtypes=False):
-            class_paths = get_all_subclass_paths(typehint)
-            if class_paths:
-                extra = ", known subclasses: " + ", ".join(class_paths)
+        class_paths = get_all_subclass_paths(self._typehint, closed_types=False)
+        if class_paths:
+            extra = ", known subclasses: " + ", ".join(class_paths)
         return extra
 
     def completer(self, prefix, **kwargs):
@@ -837,9 +867,8 @@ def is_pathlike(typehint) -> bool:
 
 def is_list_pathlike(typehint) -> bool:
     typehint_origin = get_typehint_origin(typehint)
-    if typehint_origin in sequence_origin_types:
-        subtype = typehint.__args__[0]
-        return is_pathlike(subtype)
+    if typehint_origin in sequence_origin_types and hasattr(typehint, "__args__"):
+        return is_pathlike(typehint.__args__[0])
     return False
 
 
@@ -923,6 +952,7 @@ def resolve_forward_ref(ref, global_vars=None):
 unresolved_reason = "failed to resolve, e.g. a missing import or a typo"
 unsupported_reason = "not a supported type"
 unrebuildable_reason = "could not be rebuilt with its unvalidatable subtypes replaced"
+untyped_reason = "no type annotation"
 
 
 class UnvalidatedType:
@@ -957,10 +987,28 @@ class UnvalidatedType:
         return f"Unvalidated<{strip_module_names(self.name)}>"
 
     def __eq__(self, other):
-        return isinstance(other, UnvalidatedType) and other.name == self.name
+        # the class is part of the comparison, since subclasses stand for a different reason
+        return type(other) is type(self) and other.name == self.name
 
     def __hash__(self):
-        return hash((UnvalidatedType, self.name))
+        return hash((type(self), self.name))
+
+
+class UntypedType(UnvalidatedType):
+    """Type hint that stands in for a parameter that has no type annotation, accepting any value.
+
+    Only instantiated once, see the Untyped singleton. There is no type in the
+    source code to keep, thus the help shows it as Untyped.
+    """
+
+    def __init__(self):
+        super().__init__("", reason=untyped_reason)  # no type in the source code, thus an empty name
+
+    def __repr__(self):
+        return "Untyped"
+
+
+Untyped = UntypedType()
 
 
 def accepts_any_value(typehint) -> bool:
@@ -1136,11 +1184,11 @@ def get_typed_dict_annotations(typed_dict, logger=None) -> dict:
             global_vars = {}
             update_module_global_vars(module, global_vars, logger)
         annotations.update(resolve_module_annotations(module, module_annotations, global_vars, logger))
-    return {k: resolve_typed_dict_key_type_vars(annotations[k], type_var_maps[k]) for k in typed_dict.__annotations__}
+    return {k: resolve_annotation_type_vars(annotations[k], type_var_maps[k]) for k in typed_dict.__annotations__}
 
 
-def resolve_typed_dict_key_type_vars(annotation, type_var_map: dict):
-    """Returns the annotation of a TypedDict key with the TypeVars in it resolved.
+def resolve_annotation_type_vars(annotation, type_var_map: dict):
+    """Returns the annotation of a TypedDict key or a NamedTuple field with the TypeVars in it resolved.
 
     First the TypeVars that the subscript binds are substituted, then the ones
     that it doesn't are replaced by what they stand for, i.e. their default,
@@ -1157,18 +1205,85 @@ def get_typed_dict_required_keys(typed_dict, annotations: dict) -> set:
     # reflected there (e.g. below Python 3.11 or with postponed annotations), so they are
     # adjusted based on the resolved annotations.
     required_keys = set(getattr(typed_dict, "__required_keys__", set(annotations)))
-    required_keys.update({k for k, v in annotations.items() if get_typehint_origin(v) in required_types})
-    required_keys.difference_update({k for k, v in annotations.items() if get_typehint_origin(v) in not_required_types})
+    unqualified = {k: strip_read_only(v) for k, v in annotations.items()}
+    required_keys.update({k for k, v in unqualified.items() if get_typehint_origin(v) in required_types})
+    required_keys.difference_update({k for k, v in unqualified.items() if get_typehint_origin(v) in not_required_types})
     return required_keys
 
 
 def get_typed_dict_key_type(annotation):
-    # Required and NotRequired only change the requiredness of a key, not its type
+    # Required and NotRequired only change the requiredness of a key and ReadOnly only marks it as
+    # not mutable, so none of them change its type. ReadOnly can wrap or be wrapped by the others.
+    annotation = strip_read_only(annotation)
     if get_typehint_origin(annotation) in not_required_required_types:
-        return annotation.__args__[0]
+        annotation = strip_read_only(annotation.__args__[0])
     return annotation
 
 
+def _is_namedtuple_class(typehint) -> bool:
+    return inspect.isclass(typehint) and issubclass(typehint, tuple) and hasattr(typehint, "_fields")
+
+
+def get_namedtuple_type(typehint):
+    """Returns the NamedTuple that a subscripted generic NamedTuple stands for, or the type hint unchanged.
+
+    Its type parameters don't change which fields there are, only the types of
+    the ones annotated with a TypeVar.
+    """
+    origin = getattr(typehint, "__origin__", None)
+    return origin if _is_namedtuple_class(origin) else typehint
+
+
+def is_namedtuple(typehint) -> bool:
+    """Whether a type hint is a NamedTuple, i.e. a tuple subclass that has named fields.
+
+    Includes a subscripted generic one, see get_namedtuple_type.
+    """
+    return _is_namedtuple_class(get_namedtuple_type(typehint))
+
+
+def is_structured_value_type(typehint) -> bool:
+    """Whether a type hint is a structure of named keys or fields, i.e. a TypedDict or a NamedTuple.
+
+    Their value is not a class to instantiate, so it is never given as a class
+    path and a ``--*.help`` option refers to them by name.
+    """
+    return is_typed_dict(typehint) or is_namedtuple(typehint)
+
+
+def get_namedtuple_annotations(namedtuple, logger=None) -> dict:
+    """Returns the resolved annotation of each field of a NamedTuple.
+
+    A field without an annotation, i.e. from an untyped ``collections.namedtuple``,
+    accepts any value, the same as an unparameterized ``dict``.
+    """
+    from ._postponed_annotations import get_global_vars
+
+    typehint = namedtuple
+    namedtuple = get_namedtuple_type(typehint)
+    type_var_map = get_type_var_map(typehint, namedtuple)
+    annotations: dict = {}
+    for cls in reversed(namedtuple.__mro__):
+        annotations.update(getattr(cls, "__annotations__", None) or {})
+    annotations = {f: annotations[f] for f in namedtuple._fields if f in annotations}
+    global_vars = get_global_vars(namedtuple, logger)
+    resolved = resolve_module_annotations(namedtuple.__module__, annotations, global_vars, logger)
+    return {f: resolve_annotation_type_vars(resolved.get(f, Any), type_var_map) for f in namedtuple._fields}
+
+
+def get_namedtuple_value_as_dict(val, namedtuple, fields) -> dict:
+    """Returns the fields given for a NamedTuple as a dict, from any of its accepted spellings."""
+    if isinstance(val, namedtuple):
+        return val._asdict()
+    if isinstance(val, (list, tuple)):
+        if len(val) > len(fields):
+            raise_unexpected_value(f"Expected at most {len(fields)} values", val)
+        return dict(zip(fields, val))
+    if not isinstance(val, dict):
+        raise_unexpected_value(f"Expected a NamedTuple {namedtuple.__name__}, given as an array or an object", val)
+    return val.copy()
+
+
 def is_typed_dict_subtype(subtype, typed_dict, logger=None) -> bool:
     # TypedDicts don't support issubclass, so as specified in PEP 589 the check is done
     # structurally, i.e. the subtype must have all keys of the typed dict, with the same
@@ -1360,10 +1475,13 @@ def adapt_typehints(
         if isinstance(val, ModuleType):
             if serialize:
                 val = val.__name__
-        elif not is_importable_module_path(val):
-            raise_unexpected_value("Expected an import path corresponding to a module", val)
-        elif instantiate_classes:
-            val = import_module(val)
+        else:
+            if isinstance(val, str):
+                check_import_path(val)
+            if not is_importable_module_path(val):
+                raise_unexpected_value("Expected an import path corresponding to a module", val)
+            elif instantiate_classes:
+                val = import_module(val)
 
     # UnionType and GenericAlias
     elif typehint in type_expression_types:
@@ -1374,6 +1492,8 @@ def adapt_typehints(
             expected = f"Expected a string with a {type_expression_types[typehint]} type expression"
             try:
                 type_expression = str_to_type_expression(val)
+            except ImportDenied:
+                raise
             except Exception as ex:
                 raise_unexpected_value(expected, val, ex)
             if not isinstance(type_expression, typehint):
@@ -1387,13 +1507,17 @@ def adapt_typehints(
         sorted_subtypes = sort_subtypes_for_union(subtypehints, val, prev_val, append)
         for subtype in sorted_subtypes:
             try:
-                vals.append(adapt_typehints(val, subtype, **adapt_kwargs))
-                break
+                # a pristine value, since adapting can modify it in place
+                subtype_val = adapt_typehints(pristine_value(val), subtype, **adapt_kwargs)
             except Exception as ex:
                 if subtype is str and not isinstance(val, str) and isinstance(orig_val, str):
                     vals.append(orig_val)
                     continue
                 vals.append(ex)
+                continue
+            vals.append(subtype_val)
+            if not sub_defaults_invalidate_value(subtype_val, subtype, sorted_subtypes, adapt_kwargs):
+                break
         if all(isinstance(v, Exception) for v in vals):
             raise_union_unexpected_value(sorted_subtypes, val, vals)
         val = next((v for v in reversed(vals) if not isinstance(v, Exception)))
@@ -1414,10 +1538,10 @@ def adapt_typehints(
         if not serialize:
             if typehint_origin in {Tuple, tuple}:
                 val = tuple(val)
-            elif typehint_origin is frozenset:
-                val = frozenset(val)
-            else:
-                val = set(val)
+            elif all(isinstance(v, abc.Hashable) for v in val):
+                val = frozenset(val) if typehint_origin is frozenset else set(val)
+            # values that are not hashable, e.g. subclass specs, are kept as a
+            # list and become a set once the classes are instantiated
 
     # List, Iterable or Sequence
     elif typehint_origin in sequence_origin_types:
@@ -1516,11 +1640,43 @@ def adapt_typehints(
         elif typehint_origin is OrderedDict:
             val = dict(val) if serialize else OrderedDict(val)
 
-    # TypedDict NotRequired and Required
-    elif typehint_origin in not_required_required_types:
-        assert len(subtypehints) == 1, "(Not)Required requires a single type argument"
+    # TypedDict Required, NotRequired and ReadOnly
+    elif typehint_origin in typed_dict_key_qualifiers:
+        assert len(subtypehints) == 1, "A TypedDict key qualifier requires a single type argument"
         val = adapt_typehints(val, subtypehints[0], **adapt_kwargs)
 
+    # NamedTuple
+    elif is_namedtuple(typehint):
+        annotations = get_namedtuple_annotations(typehint, logger)
+        # a subscripted generic NamedTuple is built as its unsubscripted form, see get_namedtuple_type
+        typehint = get_namedtuple_type(typehint)
+        fields = typehint._fields
+        if isinstance(val, NestedArg):
+            prev = prev_val._asdict() if isinstance(prev_val, typehint) else prev_val
+            field, field_val = val.key, val.val
+            if isinstance(field, str) and "." in field:
+                # kept as a NestedArg, so that the field merges it with its own previous value
+                field, sub_key = field.split(".", 1)
+                field_val = NestedArg(key=sub_key, val=field_val)
+            val = {**prev, field: field_val} if isinstance(prev, dict) else {field: field_val}
+        val = get_namedtuple_value_as_dict(val, typehint, fields)
+        extra_fields = val.keys() - set(fields)
+        if extra_fields:
+            raise_unexpected_value(f"Unexpected fields: {extra_fields}", val)
+        missing_fields = set(fields) - typehint._field_defaults.keys() - val.keys()
+        if missing_fields:
+            raise_unexpected_value(f"Missing required fields: {missing_fields}", val)
+        for k, v in val.items():
+            kwargs = adapt_kwargs.copy()
+            if kwargs.get("prev_val"):
+                prev_field = kwargs["prev_val"]
+                prev_field = prev_field._asdict() if isinstance(prev_field, typehint) else prev_field
+                kwargs["prev_val"] = prev_field.get(k) if isinstance(prev_field, dict) else None
+            # what can't be validated accepts any value, as the help shows it
+            val[k] = adapt_typehints(v, replace_unvalidatable_typehints(annotations[k]), **kwargs)
+        if not serialize:
+            val = typehint(**val)
+
     # Callable
     elif (
         typehint_origin in callable_origin_types
@@ -1532,7 +1688,7 @@ def adapt_typehints(
                 val, partial_skip_args = adapt_partial_callable_class(typehint, val)
                 val = adapt_class_type(val, True, False, sub_add_kwargs, partial_skip_args=partial_skip_args)
             else:
-                val = object_path_serializer(val)
+                val = serialize_as_import_path(val)
         else:
             adapted = adapt_subconfig_path(val, typehint, adapt_kwargs)
             if adapted is not not_a_subconfig_path:
@@ -1548,6 +1704,11 @@ def adapt_typehints(
                     if inspect.isclass(val_obj):
                         val = Namespace(class_path=class_path)
                     elif callable(val_obj):
+                        subclass_types = get_subclass_types(return_type)
+                        if subclass_types and not function_returns_subclass(val_obj, subclass_types, logger):
+                            raise ImportError(
+                                f"Expected '{class_path}' to be a function that returns {type_to_str(return_type)}."
+                            )
                         val = val_obj
                     else:
                         raise ImportError(f"Unexpected import object {val_obj}")
@@ -1564,12 +1725,18 @@ def adapt_typehints(
                         )
                     val, partial_skip_args = adapt_partial_callable_class(typehint, val)
                     val_class = import_object(val["class_path"])
-                    if inspect.isclass(val_class) and not (partial_skip_args or callable_instances(val_class)):
-                        base_type = get_callable_return_type(typehint) or typehint
-                        raise ImportError(
-                            f"Expected '{val['class_path']}' to be a class that instantiates into callable "
-                            f"or a subclass of {base_type}."
-                        )
+                    if inspect.isclass(val_class) and partial_skip_args is None:
+                        # partial_skip_args is only None when not a subclass of the return type
+                        return_type = get_callable_return_type(typehint)
+                        if get_subclass_types(return_type):
+                            raise ImportError(
+                                f"Expected '{val['class_path']}' to be a subclass of {type_to_str(return_type)}."
+                            )
+                        if not callable_instances(val_class):
+                            raise ImportError(
+                                f"Expected '{val['class_path']}' to be a class that instantiates into callable "
+                                f"or a subclass of {return_type or typehint}."
+                            )
                     val["class_path"] = get_import_path(val_class)
                     val = adapt_class_type(
                         val,
@@ -1590,7 +1757,7 @@ def adapt_typehints(
     elif inspect.isclass(typehint_origin):
         if is_instance_or_supports_protocol(val, typehint):
             if serialize:
-                val = serialize_class_instance(val)
+                val = serialize_as_import_path(val)
             return val
         if serialize and isinstance(val, str):
             return val
@@ -1686,6 +1853,14 @@ def adapt_typehints(
     elif is_alias_type(typehint):
         return adapt_typehints(val, get_alias_target(typehint), **adapt_kwargs)
 
+    # NewType -- validated as the supertype that it stands for
+    elif is_new_type(typehint):
+        return adapt_typehints(val, get_new_type_supertype(typehint), **adapt_kwargs)
+
+    # LiteralString -- at runtime there is no way to tell it apart from a str
+    elif is_literal_string(typehint):
+        return adapt_typehints(val, str, **adapt_kwargs)
+
     else:
         raise RuntimeError(f"The code should never reach here: typehint={typehint}")  # pragma: no cover
 
@@ -1708,27 +1883,31 @@ protocol_irrelevant_dunder_methods = {
 }
 
 
-def get_protocol_method_signature(class_type, name, logger):
-    """Returns the parameters (excluding self) and return type of a method, with annotations resolved.
+def get_protocol_signature(function, logger, skip_self: bool = False):
+    """Returns the parameters and return type of a function, with annotations resolved.
 
     In contrast to get_signature_parameters, the signature is taken as declared, i.e. ``*args`` and
     ``**kwargs`` are not resolved into the parameters that they might accept, since for protocols
-    what matters is how the method can be called.
+    what matters is how the function can be called.
     """
     from jsonargparse._parameter_resolvers import ParamData, parameter_attributes
     from jsonargparse._postponed_annotations import evaluate_postponed_annotations, get_return_type
 
+    signature = inspect.signature(function)
+    params = [ParamData(**{a: getattr(p, a) for a in parameter_attributes}) for p in signature.parameters.values()]
+    evaluate_postponed_annotations(params, function, None, logger)
+    return (params[1:] if skip_self else params), get_return_type(function, logger)
+
+
+def get_protocol_method_signature(class_type, name, logger):
+    """Returns the parameters (excluding self) and return type of a method, see get_protocol_signature."""
     method = inspect.getattr_static(class_type, name)
     skip_self = not isinstance(method, staticmethod)
     if isinstance(method, (staticmethod, classmethod)):
         method = method.__func__
     if not inspect.isfunction(method):
         raise ValueError(f"Expected {class_type.__name__}.{name} to be a function, but got {method}.")
-
-    signature = inspect.signature(method)
-    params = [ParamData(**{a: getattr(p, a) for a in parameter_attributes}) for p in signature.parameters.values()]
-    evaluate_postponed_annotations(params, method, None, logger)
-    return (params[1:] if skip_self else params), get_return_type(method, logger)
+    return get_protocol_signature(method, logger, skip_self=skip_self)
 
 
 def type_var_wildcard_matches(proto_annotation, value_annotation) -> bool:
@@ -1862,32 +2041,50 @@ def protocol_params_match(proto_params, value_params) -> bool:
     return all(p.default is not empty for n, p in value_kw.items() if n not in proto_kw)
 
 
+def get_protocol_members(protocol) -> list[str]:
+    """Returns the names of the methods that an implementation of a protocol must have."""
+    members = []
+    for name, _ in inspect.getmembers(protocol, predicate=inspect.isfunction):
+        is_dunder = name.startswith("__") and name.endswith("__")
+        if (not is_dunder and name.startswith("_")) or (is_dunder and name in protocol_irrelevant_dunder_methods):
+            continue
+        members.append(name)
+    return members
+
+
+def substitute_protocol_type_vars(proto_params, proto_return, type_var_map):
+    """Substitutes in place the TypeVars in the parameters and returns the substituted return type.
+
+    A subscripted generic protocol is implemented by what its type arguments say,
+    e.g. Proto[int] by a run(self, x: int), the same as static type checkers do.
+    """
+    for param in proto_params:
+        param.annotation = substitute_type_vars(param.annotation, type_var_map)
+    return substitute_type_vars(proto_return, type_var_map)
+
+
 def implements_protocol(value, protocol) -> bool:
-    if not inspect.isclass(value) or value is object or not is_protocol(protocol):
+    if not is_protocol(protocol) or value is object:
+        return False
+    if inspect.isfunction(value):
+        return function_implements_protocol(value, protocol)
+    if not inspect.isclass(value):
         return False
     origin = get_protocol_origin(protocol)
     type_var_map = get_type_var_map(protocol, origin)
     protocol = origin
 
     logger = parse_logger(True, "implements_protocol")
-    members = 0
-    for name, _ in inspect.getmembers(protocol, predicate=inspect.isfunction):
-        is_dunder = name.startswith("__") and name.endswith("__")
-        if (not is_dunder and name.startswith("_")) or (is_dunder and name in protocol_irrelevant_dunder_methods):
-            continue
+    members = get_protocol_members(protocol)
+    for name in members:
         if not hasattr(value, name):
             return False
-        members += 1
         try:
             value_params, value_return = get_protocol_method_signature(value, name, logger)
         except (ValueError, TypeError):
             return False
         proto_params, proto_return = get_protocol_method_signature(protocol, name, logger)
-        # a subscripted generic protocol is implemented by what its type arguments say,
-        # e.g. Proto[int] by a run(self, x: int), the same as static type checkers do
-        for param in proto_params:
-            param.annotation = substitute_type_vars(param.annotation, type_var_map)
-        proto_return = substitute_type_vars(proto_return, type_var_map)
+        proto_return = substitute_protocol_type_vars(proto_params, proto_return, type_var_map)
         if not protocol_params_match(proto_params, value_params):
             return False
         if not protocol_type_matches(proto_return, value_return):
@@ -1895,6 +2092,22 @@ def implements_protocol(value, protocol) -> bool:
     return True if members else False
 
 
+def function_implements_protocol(function, protocol) -> bool:
+    """Whether a function can be called in all the ways that the __call__ of a protocol can.
+
+    Only a protocol whose single method is __call__ can be implemented by a function,
+    since a function doesn't have any other method.
+    """
+    origin = get_protocol_origin(protocol)
+    if get_protocol_members(origin) != ["__call__"]:
+        return False
+    logger = parse_logger(True, "implements_protocol")
+    proto_params, proto_return = get_protocol_method_signature(origin, "__call__", logger)
+    proto_return = substitute_protocol_type_vars(proto_params, proto_return, get_type_var_map(protocol, origin))
+    value_params, value_return = get_protocol_signature(function, logger)
+    return protocol_params_match(proto_params, value_params) and protocol_type_matches(proto_return, value_return)
+
+
 def is_protocol(class_type) -> bool:
     return getattr(class_type, "_is_protocol", False)
 
@@ -1918,7 +2131,8 @@ def is_subclass_or_implements_protocol(value, class_type) -> bool:
 
 def is_instance_or_supports_protocol(value, class_type):
     if is_protocol(class_type):
-        return is_subclass_or_implements_protocol(value.__class__, class_type)
+        # a function implements a callable protocol by itself, any other value by its class
+        return implements_protocol(value if inspect.isfunction(value) else value.__class__, class_type)
     return is_instance(value, class_type)
 
 
@@ -1973,6 +2187,7 @@ def subclass_spec_as_namespace(val, prev_val=None):
             prev_val = Namespace(class_path=prev_val)
     if isinstance(val, dict):
         val = Namespace(val)
+    val.pop(config_schema_key, None)  # only meant for editors, see completion type jsonschema
     if "init_args" in val and isinstance(val["init_args"], dict):
         val["init_args"] = Namespace(val["init_args"])
     if not is_subclass_spec(val) and isinstance(prev_val, (Namespace, dict)) and "class_path" in prev_val:
@@ -2002,6 +2217,7 @@ def is_single_class_type(typehint, typehint_origin, closed_class):
         )
         and typehint not in leaf_or_root_types
         and not is_typed_dict(typehint)
+        and not is_namedtuple(typehint)
         and not get_registered_type(typehint)
         and not is_pydantic_type(typehint)
         and not is_subclass(typehint, (Path, Enum))
@@ -2017,24 +2233,38 @@ is_single_subclass_type = partial(is_single_class_type, closed_class=False)
 is_single_subclass_or_closed_type = partial(is_single_class_type, closed_class=True)
 
 
-def yield_class_types(typehint, is_single, also_lists=False, callable_return=False):
+def yield_class_types(typehint, is_single, also_lists=False, also_containers=False, callable_return=False):
     typehint = typehint_from_action(typehint)
     if typehint is None:
         return
     typehint = get_unaliased_type(get_optional_arg(get_unaliased_type(typehint)))
     typehint_origin = get_typehint_origin(typehint)
-    kwargs = {"is_single": is_single, "also_lists": also_lists, "callable_return": callable_return}
+    kwargs = {
+        "is_single": is_single,
+        "also_lists": also_lists,
+        "also_containers": also_containers,
+        "callable_return": callable_return,
+    }
     if callable_return and (typehint_origin in callable_origin_types or is_instance_factory_protocol(typehint)):
         return_type = get_callable_return_type(typehint)
         if return_type:
             yield from yield_class_types(return_type, **kwargs)
-    elif typehint_origin == Union or (also_lists and typehint_origin in sequence_origin_types):
-        for subtype in typehint.__args__:
+    elif also_containers and typehint_origin in mapping_origin_types and not is_typed_dict(typehint):
+        # only the value type of mappings can be a class, since keys are always simple types
+        for subtype in getattr(typehint, "__args__", [])[1:]:
             yield from yield_class_types(subtype, **kwargs)
+    elif (
+        typehint_origin == Union
+        or ((also_lists or also_containers) and typehint_origin in sequence_origin_types)
+        or (also_containers and typehint_origin in tuple_set_origin_types)
+    ):
+        for subtype in typehint.__args__:
+            if subtype is not Ellipsis:
+                yield from yield_class_types(subtype, **kwargs)
     if is_single(typehint, typehint_origin):
-        if is_typed_dict(typehint):
-            # a subscripted generic TypedDict is yielded as is, since its keys are
-            # resolved from it, substituting what it is subscripted with
+        if is_structured_value_type(typehint):
+            # a subscripted generic TypedDict or NamedTuple is yielded as is, since its keys or
+            # fields are resolved from it, substituting what it is subscripted with
             yield typehint
         else:
             # a subscripted user defined generic, e.g. Strategy[T], is yielded as its origin
@@ -2042,10 +2272,14 @@ def yield_class_types(typehint, is_single, also_lists=False, callable_return=Fal
             yield get_generic_origin(typehint)
 
 
-def get_subclass_types(typehint, also_lists=False, callable_return=False):
+def get_subclass_types(typehint, also_lists=False, also_containers=False, callable_return=False):
     types = tuple(
         yield_class_types(
-            typehint, is_single=is_single_subclass_type, also_lists=also_lists, callable_return=callable_return
+            typehint,
+            is_single=is_single_subclass_type,
+            also_lists=also_lists,
+            also_containers=also_containers,
+            callable_return=callable_return,
         )
     )
     return types or None
@@ -2064,12 +2298,14 @@ def get_subclass_or_closed_types(typehint, also_lists=False, callable_return=Fal
 
 
 def is_single_help_type(typehint, typehint_origin):
-    return is_typed_dict(typehint) or is_single_subclass_or_closed_type(typehint, typehint_origin)
+    return is_structured_value_type(typehint) or is_single_subclass_or_closed_type(typehint, typehint_origin)
 
 
 def get_help_types(typehint):
     """Types in a type hint for which a --*.help option shows the accepted arguments."""
-    types = tuple(yield_class_types(typehint, is_single=is_single_help_type, also_lists=True, callable_return=True))
+    types = tuple(
+        yield_class_types(typehint, is_single=is_single_help_type, also_containers=True, callable_return=True)
+    )
     return types or None
 
 
@@ -2080,6 +2316,20 @@ def get_subclass_names(typehint, callable_return=False):
     )
 
 
+def function_returns_subclass(function, subclass_types, logger) -> bool:
+    """Whether the return type of a function is a subclass of the given types."""
+    from ._postponed_annotations import get_return_type
+    from ._stubs_resolver import get_stub_return_type
+
+    try:
+        return_type = get_return_type(function, logger)
+    except ValueError:
+        return_type = None  # e.g. a builtin that doesn't have an inspectable signature
+    if return_type in {None, inspect._empty}:
+        return_type = get_stub_return_type(function, logger)
+    return is_subclass(return_type, subclass_types)
+
+
 def adapt_partial_callable_class(callable_type, subclass_spec):
     partial_skip_args = None
     return_type = get_callable_return_type(callable_type)
@@ -2103,7 +2353,7 @@ def adapt_partial_callable_class(callable_type, subclass_spec):
     return subclass_spec, partial_skip_args
 
 
-def get_all_subclass_paths(cls: type, include_abstract: bool = False) -> list[str]:
+def get_all_subclass_paths(cls: type, include_abstract: bool = False, closed_types: bool = True) -> list[str]:
     subclass_list = []
 
     def is_local(cl):
@@ -2113,10 +2363,6 @@ def get_all_subclass_paths(cls: type, include_abstract: bool = False) -> list[st
         return "._" in class_path
 
     def add_subclasses(cl):
-        if hasattr(cl, "__args__") and get_typehint_origin(cl) in sequence_origin_types.union({Union}):
-            for arg in cl.__args__:
-                add_subclasses(arg)
-            return
         try:
             class_path = get_import_path(cl)
         except (ImportError, AttributeError) as err:  # Attribute is added in case of dot notation imports
@@ -2131,19 +2377,29 @@ def get_all_subclass_paths(cls: type, include_abstract: bool = False) -> list[st
         for subclass in cl.__subclasses__() if hasattr(cl, "__subclasses__") else []:
             add_subclasses(subclass)
 
-    if get_typehint_origin(cls) in callable_origin_types:
-        cls = cls.__args__[-1]  # type: ignore[attr-defined]
-
-    if get_typehint_origin(cls) in {Union, Type, type}:
-        for arg in cls.__args__:  # type: ignore[union-attr]
-            if ActionTypeHint.is_subclass_typehint(arg, also_lists=True) and arg not in {object, type}:
-                add_subclasses(arg)
-    else:
-        add_subclasses(cls)
+    for class_type in get_class_types(cls, closed_types=closed_types):
+        add_subclasses(class_type)
 
     return subclass_list
 
 
+def get_class_types(typehint, closed_types: bool = True) -> tuple:
+    """Classes in a type hint for which a class path is accepted as value.
+
+    Types that have subclasses disabled only accept their own class path, so they
+    are excluded when closed_types is False, e.g. to show the known subclasses.
+    """
+    typehint = get_unaliased_type(get_optional_arg(get_unaliased_type(typehint)))
+    if get_typehint_origin(typehint) in {Type, type}:
+        args = getattr(typehint, "__args__", ())
+        return tuple(a for a in args if ActionTypeHint.is_subclass_typehint(a))
+    if inspect.isclass(typehint) or is_generic_class(typehint):
+        cls = get_generic_origin(typehint)
+        is_single = is_single_subclass_or_closed_type if closed_types else is_single_subclass_type
+        return (cls,) if is_single(cls, get_typehint_origin(cls)) else ()
+    return get_subclass_types(typehint, also_containers=True, callable_return=True) or ()
+
+
 def resolve_class_path_by_name(cls: type | tuple[type], name: str) -> str:
     class_path = name
     if "." not in class_path:
@@ -2267,7 +2523,7 @@ def adapt_class_type(
         # kept as is for an Any typed parameter, which must not be expanded into kwargs
         init_kwargs = dict(init_args.items(branches=True, nested=False))
 
-        if partial_skip_args:
+        if partial_skip_args is not None:  # an empty set for a factory that takes no arguments
             return partial(
                 instantiator_fn,
                 val_class,
@@ -2338,7 +2594,9 @@ def subclasses_disabled_remove_class_path(value):
         elif isinstance(val, list):
             value[key] = [subclasses_disabled_remove_class_path(item) for item in val]
         elif isinstance(val, tuple):
-            value[key] = tuple(subclasses_disabled_remove_class_path(item) for item in val)
+            items = [subclasses_disabled_remove_class_path(item) for item in val]
+            # a NamedTuple is rebuilt as itself, since it is not constructed from an iterable
+            value[key] = type(val)(*items) if is_namedtuple(type(val)) else tuple(items)
 
     if value.pop(subclasses_disabled_meta_key, False):
         init_args = Namespace({**value.get("init_args", {}), **value.get("dict_kwargs", {})})
@@ -2544,6 +2802,33 @@ def rebuild_typehint_args(typehint, new_args):
         return typehint
 
 
+def pristine_value(val):
+    """Copy of a value, so that adapting it against a union subtype does not affect the others."""
+    return val.clone() if isinstance(val, Namespace) else val
+
+
+def sub_defaults_invalidate_value(value, subtype, subtypes, adapt_kwargs) -> bool:
+    """Whether the sub-defaults that a union subtype added make the value invalid for it.
+
+    Sub-defaults are added leniently, so a class subtype can add a placeholder for a required
+    parameter, e.g. the object that an instance factory receives when called. The placeholder
+    then invalidates the value, both for the subtype that added it and for the subtypes that
+    would have accepted the value without it, see sub_defaults_context.
+    """
+    if not (
+        sub_defaults.get()
+        and is_subclass_spec(value)
+        and any(ActionTypeHint.is_return_subclass_typehint(s) for s in subtypes)
+    ):
+        return False
+    with parser_context(lenient_check=False):
+        try:
+            adapt_typehints(value.clone(), subtype, **adapt_kwargs)
+        except Exception:
+            return True
+    return False
+
+
 def sort_subtypes_for_union(subtypes, val, prev_val, append):
     """Sorts the subtypes of a union for the parsing of a given value.
 
@@ -2717,14 +3002,14 @@ def typehint_metavar(typehint):
     return metavar
 
 
-def serialize_class_instance(val):
-    with suppress(Exception):
-        import_path = get_import_path(val)
-        if import_path and import_object(import_path) is val:
-            return import_path
-    val = f"Unable to serialize instance {val}"
-    warning(val)
-    return val
+def serialize_as_import_path(val):
+    """Serializes an object as its import path, warning when it can't be imported back."""
+    try:
+        return object_path_serializer(val)
+    except ValueError:
+        val = f"Unable to serialize instance {val}"
+        warning(val)
+        return val
 
 
 def typehint_from_value(val):
@@ -2768,7 +3053,7 @@ def serialize_unvalidated(val, adapt_kwargs):
         return val
     typehint = typehint_from_value(val)
     if typehint is None:
-        return serialize_class_instance(val)
+        return serialize_as_import_path(val)
     if isinstance(val, dict):
         adapt_val = dict(val)  # adapt_typehints serializes the items in place, so give it a copy
     elif isinstance(val, list):
diff --git a/jsonargparse/_util.py b/jsonargparse/_util.py
index 18a4163..b02a49c 100644
--- a/jsonargparse/_util.py
+++ b/jsonargparse/_util.py
@@ -1,5 +1,6 @@
 """Collection of general functions and classes."""
 
+import functools
 import inspect
 import os
 import textwrap
@@ -19,6 +20,7 @@ from typing import (
 )
 
 from ._common import (
+    check_import_path,
     get_generic_origin,
     parser_capture,
     parser_context,
@@ -184,12 +186,18 @@ def parse_value_or_config(value: Any, enable_path: bool = True, simple_types: bo
     return value, cfg_path
 
 
-def import_object(name: str):
-    """Returns an object in a module given its dot import path."""
+def import_object(name: str, check_path: bool = True):
+    """Returns an object in a module given its dot import path.
+
+    ``check_path`` must only be false when the path comes from code, e.g. a type
+    annotation, instead of from a parsed value.
+    """
     if not isinstance(name, str) or "." not in name:
         raise ValueError(f"Expected a dot import path string: {name}")
     if not all(x.isidentifier() for x in name.split(".")):
         raise ValueError(f"Unexpected import path format: {name}")
+    if check_path:
+        check_import_path(name)
     name_module, name_object = name.rsplit(".", 1)
     try:
         parent = __import__(name_module, fromlist=[name_object])
@@ -199,12 +207,57 @@ def import_object(name: str):
         name_module, name_object1 = name_module.rsplit(".", 1)
         parent = getattr(__import__(name_module, fromlist=[name_object1]), name_object1)
     obj = getattr(parent, name_object)
+    if check_path:
+        for canonical in canonical_import_paths(obj):
+            if canonical != name:
+                check_import_path(canonical)
     if not (inspect.isclass(obj) or inspect.ismodule(obj)):
         # an instance doesn't know where it was imported from, so it is remembered to make it serializable
         resolved_import_paths.add(obj, name)
     return obj
 
 
+def canonical_import_path(obj) -> str | None:
+    """Returns where an object is defined, which can differ from the path used to import it.
+
+    Modules commonly import others, e.g. ``import os``, so ``some.module.os.system``
+    imports and gives the same object as ``os.system``. Not ``get_import_path``
+    because that gives the shortest path, which can be a re-export that hides where
+    the object is defined, and it fails for objects that have no import path.
+    """
+    if inspect.ismodule(obj):
+        return obj.__name__
+    if not (inspect.isclass(obj) or inspect.isroutine(obj)):
+        return None
+    module = getattr(obj, "__module__", None)
+    qualname = getattr(obj, "__qualname__", None)
+    return f"{module}.{qualname}" if module and qualname else None
+
+
+def canonical_import_paths(obj) -> set:
+    """Returns the canonical paths that must be allowed for an object to be usable.
+
+    A class, routine or module has a single defining path. An object that instead
+    wraps or exposes a callable without an import path of its own, e.g. a
+    ``functools.partial`` or a callable instance, is denied by the callable it
+    reaches: the bound function for a partial and the defining class for an
+    instance. Otherwise binding or instancing a denied callable under an allowed
+    name would evade the denylist.
+    """
+    paths: set = set()
+    stack = [obj]
+    while stack:
+        current = stack.pop()
+        canonical = canonical_import_path(current)
+        if canonical:
+            paths.add(canonical)
+        if isinstance(current, functools.partial):
+            stack.append(current.func)  # a partial is denied by the callable it binds
+        elif not (inspect.isclass(current) or inspect.ismodule(current) or inspect.isroutine(current)):
+            stack.append(type(current))  # a callable instance is denied by its class
+    return paths
+
+
 unresolvable_import_paths: dict[Any, str] = {}
 
 
@@ -313,7 +366,7 @@ def get_import_path(value: Any) -> str | None:
 def object_path_serializer(value):
     try:
         path = get_import_path(value)
-        reimported = import_object(path)
+        reimported = import_object(path, check_path=False)
         if value is not reimported:
             raise ValueError
         return path
@@ -353,6 +406,14 @@ def unique(iterable):
     return unique_items
 
 
+def iter_to_or_str(val) -> str:
+    """Joins the given strings into an enumeration, e.g. "a, b or c"."""
+    val = unique(val)
+    if len(val) == 1:
+        return str(val[0])
+    return ", ".join(str(x) for x in val[:-1]) + f" or {val[-1]}"
+
+
 def iter_to_set_str(val, sep=","):
     val = unique(val)
     if len(val) == 1:
diff --git a/jsonargparse/typing.py b/jsonargparse/typing.py
index f19ef02..184d13b 100644
--- a/jsonargparse/typing.py
+++ b/jsonargparse/typing.py
@@ -9,7 +9,7 @@ import sys
 from collections.abc import Callable
 from typing import Any, TypeAlias, get_type_hints
 
-from ._common import ClassType, is_final_class, is_subclass, path_dump_preserve_relative
+from ._common import ClassType, get_settings_logger, is_final_class, is_subclass, path_dump_preserve_relative
 from ._deprecated import renamed_parameter_warning
 from ._namespace import Namespace
 from ._optionals import final, is_alias_type, pydantic_support
@@ -436,6 +436,8 @@ def path_type(mode: str, docstring: str | None = None, **kwargs) -> TypeAlias:
 
 
 class RegisteredType:
+    _eq_attrs = ["class_type", "serializer", "base_deserializer", "deserializer_exceptions", "type_check"]
+
     def __init__(
         self,
         class_type: _TypeClass,
@@ -443,15 +445,17 @@ class RegisteredType:
         deserializer: Callable | None,
         deserializer_exceptions: type[Exception] | tuple[type[Exception], ...],
         type_check: Callable,
+        module: str,
     ):
         self.class_type = class_type
         self.serializer = serializer
         self.base_deserializer = class_type if deserializer is None else deserializer
         self.deserializer_exceptions = deserializer_exceptions
         self.type_check = type_check
+        self.module = module
 
     def __eq__(self, other):
-        return all(getattr(self, k) == getattr(other, k) for k in ["class_type", "serializer", "base_deserializer"])
+        return all(getattr(self, k) == getattr(other, k) for k in self._eq_attrs)
 
     def is_value_of_type(self, value):
         return self.type_check(value, self.class_type)
@@ -466,6 +470,14 @@ class RegisteredType:
             raise ex2 from ex
 
 
+def get_registrant_module() -> str:
+    """Returns the name of the module that called the caller of this function."""
+    frame: Any = sys._getframe(2)
+    while frame.f_globals.get("__name__") == "jsonargparse._deprecated":  # skip the deprecation decorator
+        frame = frame.f_back
+    return frame.f_globals.get("__name__", "unknown")
+
+
 @renamed_parameter_warning({"type_class": "class_type"})
 def register_type(
     class_type: _TypeClass,
@@ -477,32 +489,40 @@ def register_type(
         AttributeError,
     ),
     type_check: Callable = lambda v, t: v.__class__ == t,
-    fail_already_registered: bool = True,
+    fail_already_registered: bool = False,
     uniqueness_key: tuple | None = None,
 ) -> None:
     """Registers a new type for use in jsonargparse parsers.
 
     Args:
-        class_type: The class to be registered. Python 3.12+ also supports
-            ``TypeAliasType`` aliases.
+        class_type: The class to be registered. A generic class is registered
+            unsubscripted and its registration also applies to its subscripted
+            forms. Python 3.12+ also supports ``TypeAliasType`` aliases.
         serializer: Function that converts an instance of the class to a basic type.
         deserializer: Function that converts a basic type to an instance of the
             class. Default instantiates ``class_type``.
         deserializer_exceptions: Exceptions that deserializer raises when it fails.
         type_check: Function to check if a value is of ``class_type``. Gets as arguments the value and ``class_type``.
-        fail_already_registered: Whether to fail if type has already been registered.
+        fail_already_registered: Whether to fail instead of replacing a previous registration of the type.
         uniqueness_key: Key to determine uniqueness of type.
     """
     if sys.version_info[:2] < (3, 12) and not inspect.isclass(class_type):
         raise ValueError(f"Expected class_type to be a class, got {type(class_type)}")
     elif sys.version_info[:2] >= (3, 12) and not (inspect.isclass(class_type) or is_alias_type(class_type)):
         raise ValueError(f"Expected class_type to be a class or a type alias, got {type(class_type)}")
-    type_handler = RegisteredType(class_type, serializer, deserializer, deserializer_exceptions, type_check)
-    fail_already_registered = globals().get("_fail_already_registered", fail_already_registered)
-    if not uniqueness_key and fail_already_registered and get_registered_type(class_type):
-        if type_handler == registered_type_handlers[class_type]:
+    module = get_registrant_module()
+    type_handler = RegisteredType(class_type, serializer, deserializer, deserializer_exceptions, type_check, module)
+    previous = None if uniqueness_key else get_registered_type(class_type)
+    if previous:
+        if previous == type_handler:
             return
-        raise ValueError(f'Type "{class_type}" already registered with different serializer and/or deserializer.')
+        if fail_already_registered:
+            raise ValueError(f'Type "{class_type}" already registered with different serializer and/or deserializer.')
+        class_type_name = getattr(class_type, "__name__", str(class_type))
+        get_settings_logger().debug(
+            f"Type {class_type_name!r} registered by module {module!r} replaced the previous "
+            f"registration by module {previous.module!r}"
+        )
     registered_type_handlers[class_type] = type_handler
     if uniqueness_key is not None:
         registered_types[uniqueness_key] = class_type
@@ -510,7 +530,7 @@ def register_type(
 
 def register_type_on_first_use(import_path: str, *args, **kwargs):
     registration_pending[import_path] = lambda: register_type(
-        import_object(import_path),
+        import_object(import_path, check_path=False),
         *args,
         **kwargs,
     )
@@ -524,7 +544,13 @@ def get_registered_type(class_type) -> RegisteredType | None:
             import_path = get_import_path(class_type)
             if import_path in registration_pending:
                 registration_pending.pop(import_path)()
-    return registered_type_handlers.get(class_type)
+    type_handler = registered_type_handlers.get(class_type)
+    if type_handler is None:
+        # a subscripted generic is handled by the registration of its origin, e.g. MyMapping[str, int]
+        origin = getattr(class_type, "__origin__", None)
+        if inspect.isclass(origin):
+            type_handler = get_registered_type(origin)
+    return type_handler
 
 
 def add_type(class_type: type, uniqueness_key: tuple | None, type_check: Callable | None = None):
@@ -538,8 +564,6 @@ def add_type(class_type: type, uniqueness_key: tuple | None, type_check: Callabl
     register_type(class_type, class_type._type, **kwargs)  # type: ignore[attr-defined]
 
 
-_fail_already_registered = False
-
 PositiveInt = restricted_number_type("PositiveInt", int, (">", 0), docstring="int restricted to be >0")
 NonNegativeInt = restricted_number_type("NonNegativeInt", int, (">=", 0), docstring="int restricted to be ≥0")
 PositiveFloat = restricted_number_type("PositiveFloat", float, (">", 0), docstring="float restricted to be >0")
@@ -766,6 +790,3 @@ def register_pydantic_types(typehint):
     if isinstance(args, tuple):
         for arg in args:
             register_pydantic_types(arg)
-
-
-del _fail_already_registered
UPSTREAM_PATCH
