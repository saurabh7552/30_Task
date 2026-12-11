# dacite: generic dataclasses, key conversion and error/caching fixes

This repository is the `dacite` library (`from_dict`, `Config`, ...) at version 1.8.1. Deliver the changes below as the next release would. The existing test-suite must keep passing.

## Required changes

1. **Generic dataclasses** — `from_dict` must accept a parametrised generic dataclass as `data_class`, for example `from_dict(A[X, int], data)` where `A` is a dataclass deriving from `Generic[T, U]` with fields such as `x: T` and `y: List[U]`. Type variables are replaced by the concrete types supplied, recursively (including inside `List[...]`, `Optional[...]` and similar), so that nested dicts for a field typed `T` are built into dataclass instances of the supplied type and type checking is done against the concrete types. This must also work when:
   - a dataclass inherits from a parametrised generic (`class B(A[X, int])`): its inherited fields get the concrete types;
   - a field of an ordinary dataclass is itself annotated with a parametrised generic dataclass (`z: A[X, int]`): the nested dict is built into `A[X, int]`;
   - a generic dataclass refers to itself through a string forward reference such as `"Team[T]"` inside `Optional[List[...]]`, and is built via `from_dict(Team[Employee], ...)`: nested subteams are built as teams whose type variable is also bound to `Employee`.
   A type variable that cannot be resolved falls back to the unresolved variable (only usable with `check_types=False`); binding the same type variable to two different concrete types raises `DaciteError`. Resolving generics must never mutate the original typing objects: after a call, `typing.get_type_hints(A)["x"]` must still be a plain `TypeVar`.
   Type checking (`is_instance` in `dacite.types`) must also accept a value that is an instance of the origin class of a parametrised generic dataclass.
2. **`Config.convert_key`** — new `Config` field, a callable `str -> str`, default identity. For each dataclass field, `from_dict` looks up the key `convert_key(field.name)` in the input data instead of the raw field name (e.g. a camelCase converter lets `{"firstName": ...}` populate field `first_name`). The resulting instance attributes and error paths still use the field name.
3. **Union matching** — with `strict_unions_match=True`, a union where no member matched must not crash with an internal error from popping an empty collection; it falls through to the normal "no match" behaviour.
4. **Exception context** — `MissingValueError` and `ForwardReferenceError` raised from `from_dict` must be raised with their implicit context suppressed (the `__suppress_context__` flag of the raised exception is true). Messages are unchanged.
5. **Caching** — the internal argument-based caches must distinguish arguments of different types that compare equal, so that evaluating a cached helper (such as `is_generic`) on `Optional[str]` does not make a later call to another cached helper (such as `is_generic_collection`) on the equal-comparing `str | None` return a polluted result (Python 3.10+).
6. **`Data` type** — the `dacite.data.Data` type should be permissive: any object supporting `keys()`, `__getitem__` and `__contains__` is acceptable (a structural protocol rather than `Mapping[str, Any]`).

## Notes
- Keep supporting the Python versions already supported; `typing_extensions` fallbacks are acceptable where `typing.Protocol`, `get_args` or `get_origin` are missing.
