# voluptuous: complex required keys, extra-key handling fixes, unsortable containers

This repository is voluptuous at version 0.14.0 (a Python schema validation library). Evolve it the way the next release would, delivering the changes below. The existing test-suite must keep passing, and the package's documented behaviour not listed here must stay the same.

## Required changes

1. **`Required(Any(...))` as a "at least one of these keys" requirement** — a mapping schema may now use `Required(Any("a", "b", "c"))` as a key (the `Any` validator wrapped by `Required`). The meaning is: the input mapping must contain at least one of the keys listed inside the `Any`.
   - Keys are matched by equality, so the candidate keys may be of mixed types (for example `Any("string_key", 123, 45.6)`: the input may supply the string, the int or the float key).
   - More than one candidate may be present at the same time; this is valid.
   - Each present key is still validated against the value schema given for that schema entry (for example `str`), and a bad value is reported as it would be for any other key (e.g. `expected str`).
   - If none of the candidate keys is present, validation fails with a `MultipleInvalid` containing a `RequiredFieldInvalid` whose message is `at least one of ['color', 'temperature', 'brightness'] is required`, i.e. the text `at least one of ` followed by the Python list repr of the candidate keys in the order they were given to `Any`, followed by ` is required`. For mixed types that renders as `at least one of ['string_key', 123, 45.6] is required`. The error's path is the original path plus the `Required` marker object.
   - If `Required(..., msg="...")` was given a message, that message is used instead of the default text.
   - Several such complex `Required` entries can coexist in one schema; each is checked independently and an unsatisfied one produces its own error. Satisfying one group must not satisfy another.
   - `Required` should expose whether its key is "complex" and the list of candidate keys it extracted from the `Any` (the validators inside the `Any`, in order), so the schema compiler can use them. A `Required` wrapping anything other than an `Any` behaves exactly as before. Plain `Any` keys without `Required` (and with `Optional`) behave as before.
   - When `required=True` is set on the `Schema` itself, existing semantics for ordinary keys are unchanged.

2. **`Any` keys combined with the `extra` setting** — when a schema key is a non-literal validator (such as `Any("name", "area")`), an input key that does not satisfy any schema key must be treated as an *extra* key and governed by the schema's `extra` setting before any key-validation error is reported:
   - `ALLOW_EXTRA`: the unknown key and its value are copied through to the output unchanged.
   - `REMOVE_EXTRA`: the unknown key is silently dropped from the output.
   - `PREVENT_EXTRA` (the default): behaviour is unchanged; the key-validation error is reported (for example `not a valid value @ data['additional_key']` for the `Any` example above, exactly one error). When no key-validation error was recorded, the usual `extra keys not allowed` error is used.
   Keys that do match the schema are validated and output as before.

3. **`Remove` markers and keys that also fail another schema key** — a key matched by a `Remove(...)` schema entry must be removed from the output even if some *other* schema key candidate raised a key-validation error for it while candidates were being tried. For instance, with a schema containing `Remove(All(str, starts_with_dot)): object` and a plain-function key validator `does_not_start_with_dot: Any(None)` (the latter raising `Invalid` for keys beginning with a dot), the input `{".remove": None, "ok": None}` must validate successfully and return a mapping that contains `"ok"` but not `".remove"`. In other words the "key was removed" outcome takes priority over reporting a recorded key error, and over the extra handling in change 2.

4. **`In` and `NotIn` with unsortable containers** — when validation fails, `In` and `NotIn` build their message using the container's items in sorted order. If the items cannot be ordered against each other (for example a tuple of types such as `(int, str, float)`), fall back to ordering the items by their `str()` representation instead of letting a `TypeError` escape. The raised exceptions remain `InInvalid` / `NotInInvalid`. Example messages: `value must be one of [<class 'float'>, <class 'int'>, <class 'str'>]` and `value must not be one of [<class 'float'>, <class 'int'>, <class 'str'>]`. Messages for sortable containers are unchanged (for example `value must be one of ['blue', 'red', 'yellow']`), and a custom `msg` still overrides. Membership checking itself (including containers that raise `TypeError` on `in`) is unchanged.

## Notes
- The package version string is updated by the release (`0.16.0`); nothing in the behaviour above depends on it except that `voluptuous.__version__` should read `0.16.0`.
- Python 3.9 is the minimum supported version; remaining changes in the release are typing/formatting only.
