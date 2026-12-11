# Names the checking code imports

- `util.cached(fn)` (from `zod/v4/core`) returns an object whose `value` property runs `fn` on first read and then keeps the result, including `undefined`; a throw is not cached; assigning to `value` throws a `TypeError`.
- `core.processSchema` is the renamed JSON Schema helper; `core.process` must stay exported and be the same function.
- `z.core.$ZodCheckProperties` is the class behind the `properties` check; it is constructed with a def `{ check: "properties", shape, when? }`. A custom `when` is not settable through the public API; a compiled schema containing a check that carries one must behave exactly like the interpreter (compilation falls back).
- Everything else is reached through the public entry points (`zod`, `zod/mini`, `zod/v4/core`, `zod/locales`).
