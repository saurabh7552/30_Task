jsonargparse release notes: 4.52.0

v4.52.0 (2026-09-01)
--------------------

Added
^^^^^
- New ``import_path_denylist`` and ``import_path_allowlist`` settings in
  ``set_parsing_settings`` that limit which import paths a value is allowed to
  name, so that configs from an untrusted source can't reach arbitrary code. A
  set of standard library paths that give code execution, e.g. ``os``,
  ``subprocess`` and ``pickle``, is denied by default, see
  :ref:`untrusted-configs` (`#959
  <https://github.com/mauvilsa/jsonargparse/pull/959>`__, `#960
  <https://github.com/mauvilsa/jsonargparse/pull/960>`__).
- Class types nested in a ``tuple``, ``set``, ``frozenset`` or mapping, e.g.
  ``dict[str, SomeBaseClass]``, now have a ``--*.help`` option, and subclasses
  in any container are now included in the known subclasses shown in the help
  (`#960 <https://github.com/mauvilsa/jsonargparse/pull/960>`__).
- New ``jsonschema`` completion type, i.e. ``--print_completion=jsonschema`` and
  ``parser.get_completion_script("jsonschema")``, which generates a JSON Schema
  (draft 2020-12) that describes the config files accepted by the parser,
  including descriptions from docstrings, defaults, required keys, type
  restrictions, the types that the plain argparse actions give and one entry per
  known subclass of subclass types. Configs can point to a schema with a
  ``$schema`` key, which is ignored when parsing. This feature is
  experimental, so the details of the generated schema might change in non-major
  releases (`#961 <https://github.com/mauvilsa/jsonargparse/pull/961>`__).
- A protocol whose single method is ``__call__`` is now also implemented by a
  function with a compatible signature, so the import path of a function is
  accepted as value, see :ref:`type-hints` (`#963
  <https://github.com/mauvilsa/jsonargparse/pull/963>`__).
- New ``fail_untyped="all"`` for the add signature methods and ``auto_cli``,
  which raises an exception for all parameters that don't have a type
  annotation, not only the required ones (`#965
  <https://github.com/mauvilsa/jsonargparse/pull/965>`__).
- Support for ``NamedTuple`` as a type. The value is an object with the fields
  as keys or an array of positional values, parsing gives an instance of the
  named tuple and dumping gives an object. It has a ``--*.help`` option that
  shows the accepted fields, is accepted by ``add_class_arguments`` and works
  subscripted when generic, see :ref:`type-hints` (`#967
  <https://github.com/mauvilsa/jsonargparse/pull/967>`__).
- ``TypedDict`` now accepts ``ReadOnly`` for its keys (`#967
  <https://github.com/mauvilsa/jsonargparse/pull/967>`__).
- Support for ``NewType`` and ``LiteralString`` as types. Previously they were
  not validated, i.e. any value was accepted. Now a ``NewType`` is validated as
  the supertype it stands for and a ``LiteralString`` as a ``str``, in both
  cases the help showing the name as in the source code, see :ref:`type-hints`
  (`#967 <https://github.com/mauvilsa/jsonargparse/pull/967>`__).

Fixed
^^^^^
- ``Callable`` types that have a class as return type, e.g. ``Callable[...,
  Model]``, and instance factory protocols, accepted any class whose instances
  are callable and any function, instead of only subclasses of the return type
  and functions that return it (`#959
  <https://github.com/mauvilsa/jsonargparse/pull/959>`__).
- Instance factory protocols with a ``__call__`` that takes no parameters
  instantiated the class instead of giving a factory (`#959
  <https://github.com/mauvilsa/jsonargparse/pull/959>`__).
- ``Literal`` with arguments that are attributes of the class in whose body the
  method is defined failed to resolve when annotations are postponed (`#960
  <https://github.com/mauvilsa/jsonargparse/pull/960>`__).
- ``set`` and ``frozenset`` of a class type failed to parse because subclass
  specs are not hashable (`#960
  <https://github.com/mauvilsa/jsonargparse/pull/960>`__).
- Shell completion of a ``--*.help`` option gave wrong choices when the class
  type is nested in a container or optional, e.g. ``builtins.NoneType`` for
  ``Optional[list[SomeBaseClass]]`` (`#960
  <https://github.com/mauvilsa/jsonargparse/pull/960>`__).
- Functions without a return annotation at runtime, e.g. C-implemented ones like
  ``time.localtime``, were rejected for ``Callable`` types with a class return
  type, even when a stub file gives the return type. Now with the stubs resolver
  the return type from the ``.pyi`` is used (`#963
  <https://github.com/mauvilsa/jsonargparse/pull/963>`__).
- Unsubscripted ``typing`` sequence aliases, i.e. ``List``, ``Sequence``,
  ``MutableSequence``, ``Iterable``, ``Collection``, ``Container``,
  ``Reversible`` and ``Deque``, raised ``AttributeError: __args__``, which made
  classes that have one in their signature, e.g.
  ``torch.utils.data.DataLoader``, impossible to add (`#963
  <https://github.com/mauvilsa/jsonargparse/pull/963>`__).
- ``typing.Hashable`` and ``typing.Sized`` were not supported, while the
  ``collections.abc`` spelling of the same types was. A bare one didn't validate
  and a composed one, e.g. ``Optional[Hashable]``, raised ``Unsupported type
  hint`` (`#963 <https://github.com/mauvilsa/jsonargparse/pull/963>`__).
- A ``Callable`` default that can't be imported back, was silently dumped as a
  non-importable ``<locals>`` import path. Now the default is kept as the object
  and dumping it gives the not serializable message and a warning (`#966
  <https://github.com/mauvilsa/jsonargparse/pull/966>`__).
- Types registered with ``register_type`` were ignored when the type is
  subscripted, e.g. ``os.PathLike[str]`` for a registered ``PathLike``. Now the
  registration of the unsubscripted type is used (`#966
  <https://github.com/mauvilsa/jsonargparse/pull/966>`__).
- A subscripted generic ``TypeAliasType``, e.g. ``Alias[int]`` for ``type
  Alias[T] = list[T]``, raised ``Unsupported type hint``. Unsubscripted, its
  type parameters now also stand for their default, constraints or bound, the
  same as any other ``TypeVar`` (`#967
  <https://github.com/mauvilsa/jsonargparse/pull/967>`__).
- ``Namespace.as_dict`` did not convert the namespaces nested in a ``dict`` or
  ``list`` that also holds values which are not namespaces, e.g. a ``TypedDict``
  with one key of a class type and another of a simple type. Dumping such a
  config as json failed with ``Object of type Namespace is not JSON
  serializable`` (`#967 <https://github.com/mauvilsa/jsonargparse/pull/967>`__).
- ``add_class_arguments`` given a subscripted generic class, e.g.
  ``SomeClass[int]``, did not instantiate it, giving a ``Namespace`` instead of
  an instance (`#967 <https://github.com/mauvilsa/jsonargparse/pull/967>`__).
- A ``Union`` of a class type and an instance factory for it, e.g.
  ``Union[Optimizer, Callable[[Iterable], Optimizer]]``, accepted no value at
  all. The class subtype added as sub-default a placeholder for the parameter
  that the factory receives when called, which made the value invalid for itself
  and for the factory subtype (`#968
  <https://github.com/mauvilsa/jsonargparse/pull/968>`__).
- The ``shtab-bash`` completion script printed ``tput: command not found`` on
  every completion in environments that don't have ``tput``, e.g. some
  containers. Now the colors of the completion messages are resolved once when
  the script is sourced and errors from ``tput`` are ignored, giving uncolored
  messages when it is not available (`#968
  <https://github.com/mauvilsa/jsonargparse/pull/968>`__).

Changed
^^^^^^^
- The documentation has been reworded throughout to be shorter and easier to
  read, and corrected in the places where it did not describe what the code does
  (`#964 <https://github.com/mauvilsa/jsonargparse/pull/964>`__).
- New :ref:`migrate-v5` guide that describes what needs to be changed to migrate
  from v4 to v5 (`#964 <https://github.com/mauvilsa/jsonargparse/pull/964>`__).
- Signature parameters without a type annotation now get type ``Untyped``
  instead of ``Any``, so that the help makes evident that the value is not
  validated. A parameter that has a default gets ``Union[<type of the default>,
  Untyped]`` as before, now also with ``fail_untyped=False``, which previously
  gave ``Any`` (`#965 <https://github.com/mauvilsa/jsonargparse/pull/965>`__).
- New debug logs for the cases in which the type or the requiredness of a
  signature parameter is not what the signature says: no type annotation, a
  parameter skipped because its name starts with ``_``, a ``None`` default that
  makes the type optional, a ``NotRequired`` parameter without a default and a
  parameter that is the target of a link (`#965
  <https://github.com/mauvilsa/jsonargparse/pull/965>`__).
- ``register_type`` no longer fails when the type is already registered. The new
  registration now replaces the previous one and a debug log informs about it,
  naming the module of each registration. This way a new type registered by
  jsonargparse doesn't break code that already registers it. The previous
  behavior is available with ``fail_already_registered=True`` (`#966
  <https://github.com/mauvilsa/jsonargparse/pull/966>`__).

Deprecated
^^^^^^^^^^
- Values that name a denied import path, e.g. a ``class_path`` of
  ``subprocess.Popen``, currently only emit a deprecation warning and the import
  proceeds. From v5.0.0 they will fail. Give a value to ``import_path_denylist``
  or ``import_path_allowlist`` in ``set_parsing_settings``, an empty list
  included, to get the future behavior now and silence the warning (`#959
  <https://github.com/mauvilsa/jsonargparse/pull/959>`__).


