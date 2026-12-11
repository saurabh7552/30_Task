# MiniJinja 3.0 (from 2.24.0): what changed

This is the project changelog for MiniJinja 3.0.0, 3.0.1 and 3.0.2 (relative to 2.24.0), with issue references removed, followed by the upstream migration guide. It says what changed, not how. Only the Rust crate `minijinja` is part of this task (the Go, Python, JavaScript and CLI items are listed only for context). The crate lives in `minijinja/`; build and test it from that directory with `cargo test --all-features` (the workspace members next to it are not part of this task).

# Changelog

All notable changes to MiniJinja are documented here.

## 3.0.2

* Macros and variables starting with an underscore are now private and are no longer exported from imported templates in Rust and Go, matching Jinja2.  They are not visible as attributes of a module imported with `{% import %}`, and `{% from ... import %}` of such a name is a syntax error.  `State::exports` / `State.Exports` no longer return them either, but they can still be retrieved with `lookup`.
* Fixed modules imported with `{% import %}` not being iterable in Go.
* Fixed the `indent` filter indenting blank lines of CRLF text when `blank` is false, in Rust and Go.  A blank line ended up as `"  \r"` instead of `"\r"`, leaving trailing whitespace.
* Fixed the `wordwrap` filter ignoring `break_long_words` when `break_on_hyphens` is `false`. The two arguments are independent in Jinja2, so a word longer than `width` is still broken unless `break_long_words` is `false`.
* Fixed chained integer lookups like `foo.1.0` failing with a syntax error in Rust and Go.  Like in Jinja2, a number right after a dot is now always read as an item index, so `foo.1.0` is `foo[1][0]` instead of `foo` followed by the float `1.0`.
* Fixed `\x` and octal string escapes above `\x7f` producing invalid UTF-8 in Go.  Like in Rust they now produce the code point, so `'\xe9'` is `é`.  Go now also understands the `\b` and `\f` escapes and surrogate pairs written as two `\u` escapes, and rejects a lone surrogate like Rust does.
* Added the `method` argument to the `round` filter for Jinja2 compatibility in Rust and Go.  It takes `common` (the default), `ceil` or `floor`, and both `precision` and `method` can now be passed as keyword arguments.  Integers are now rounded to a negative precision like in Jinja2, so `15|round(-1)` is `20` rather than `15`.
* Fixed Python exceptions leaking into later renders in the Python bindings.  An exception that MiniJinja did not report, for instance one raised by an iterator after a `{% break %}`, was raised in place of the next unrelated error.  Exceptions are now attached to the error that carries them.  Exceptions raised by a loader are also no longer treated as missing templates, so they are no longer ignored by `ignore missing` or skipped by an include with a list of templates.
* The Python package is now also published as free-threaded wheels for Linux, macOS and Windows: a version-specific wheel for CPython 3.14t and an `abi3t` (PEP 803) wheel for CPython 3.15+.
* The Python package metadata includes the readme again, so the PyPI page shows a project description.

## 3.0.1

* The Python package is now also published as Pyodide wheels (PEP 783 `pyemscripten` platform tag) for Pyodide 0.29 and 314 so it can be installed with `micropip`.
* The `min` and `max` filters now compare strings case-insensitively by default and accept the `case_sensitive` and `attribute` arguments for Jinja2 compatibility in Rust and Go.  Previously `["b", "P", "n"]|max` returned `n` where Jinja2 returns `P`, and passing either argument failed with too many arguments.
* Added the `default` and `base` arguments to the `int` filter and the `default` argument to the `float` filter for Jinja2 compatibility in Rust and Go.  If a default is given, it is returned for values that cannot be converted and for none instead of failing.  In Go both filters now also reject undefined values with strict undefined behavior like in Rust.
* Fixed the `format` filter ignoring keyword arguments in Go.  Like in Rust they are passed as a trailing mapping and fill `%(name)s` specs.
* Fixed whitespace control, `lstrip_blocks` and the end of line statements in Go only handling ASCII whitespace.  Like in Rust they now handle all Unicode whitespace.  Syntax errors about unexpected characters now show the character rather than its first byte.

## 3.0.0

MiniJinja 3 is a major release.  It aligns template behavior and the value
model more closely with Jinja2, makes Serde optional, makes mutable `State` the
canonical way to call back into the engine, adds built-in automatic reloading
of templates, reworks the JavaScript bindings and makes the Python bindings
considerably faster.  Errors involving undefined values and the debug info
shown for errors were improved as well.

Most projects will need some changes when upgrading.  See `UPDATING.md` for
migration instructions.  The changes below are relative to 2.24.0 and include
everything from the 3.0.0 alpha releases.

### Breaking Changes

* Made `serde` optional, explicit and disabled by default.  The rendering APIs, `context!` and `args!` now consume values and convert exclusively through `Into<Value>`.  Serde conversion is requested with the new `value::Serde` wrapper which also replaces `ViaDeserialize` for deserializing function arguments.  `Value::from_serialize` was removed.  The `deserialization` feature was removed and is now part of the `serde` feature.  Disabling the feature fully removes the dependency.
* The `json` feature no longer depends on `serde` and `serde_json`.  The `tojson` filter and JSON auto escaping now use a built-in JSON serializer.  Invalid values now fail the serialization rather than being emitted as `null`.  Floats are formatted like recent versions of `serde_json` do (for instance `1e+16` instead of `1e16`).  The `speedups` feature now uses `zmij` and `itoa` to format numbers in JSON; the output is the same without it.
* Made mutable `State` the canonical path for functions, filters, tests, objects, methods, formatters, unknown method callbacks and nested macro calls.  Read-only typed callbacks can continue to use `&State`; state mutation and dynamic calls now require `&mut State`.  Added typed render-local extensions that persist through includes, blocks and macros.  `State::get_or_set_temp_object` was removed in favor of these extensions.
* Removed Rust APIs deprecated before 3.0: `Template::render_and_return_state`, `Template::render_to_write`, `Template::eval_to_state`, the `Filter`, `Test`, `TestResult` and `ViaDeserialize` aliases, `value::intern` and the no-op `key_interning` feature.  The no-op `loader` feature was also removed; loader APIs remain available unconditionally.
* Moved `format_filter` and `FormatStyle` from the crate root into the new `formatting` module and renamed `format_filter` to `formatting::format`.
* Moved the `trim_blocks`, `lstrip_blocks` and `keep_trailing_newline` settings from `Environment` into `SyntaxConfig`.  Added `SyntaxConfig::to_builder` to modify an existing configuration.  Template introspection via `Template::undeclared_variables` now honors the whitespace settings.  `WhitespaceConfig` was removed from the `unstable_machinery` APIs.
* Removed the `custom_syntax` feature.  Custom delimiters, line statements and line comments are now always available.  The `aho-corasick` dependency was removed; start markers are now found with a simple scan which is as fast or faster and makes building a custom `SyntaxConfig` about 100 times faster.
* Empty end delimiters are now rejected with `ErrorKind::InvalidDelimiter`.
* Changed `AutoEscape::Custom` to hold a `Cow<'static, str>` so custom auto escape formats can be determined at runtime.  `AutoEscape` is no longer `Copy` and `State::auto_escape` now returns a reference.
* Changed `Value` function arguments to reject implicit keyword-argument values.  Variadic functions that intentionally capture them can use `ValueOrKwargs`.
* Added native Rust tuple conversions and `Value::from_pairs`.  Collecting pairs directly into `Value` now creates a sequence of tuples rather than a map.
* Iteration now consistently fails on invalid values that iterators yield to report errors.  Previously only loops did this while filters such as `list`, `join` or `sort`, the `in` operator and serialization processed them like other items.  The new `ValueIter::checked` helper provides the same behavior for custom code.
* `Environment::set_loader` is now generic over the returned source, which can be a `String` or a `TemplateSource`.  Closures that relied on type inference through `.into()` or only return `Ok(None)` need an explicit type.
* Discontinued the `minijinja-autoreload` crate in favor of built-in automatic reloading (see below).

### Template Behavior

These changes apply to Rust and Go and therefore also to the Python and
JavaScript bindings.

* Added first-class tuple literals and public tuple value types.  Tuples now preserve their type through serialization and sequence operations, render like Python tuples, and roundtrip as tuples through the Python bindings.  JavaScript receives evaluated tuples as arrays.
* Changed sequence and map representations to use Python-style string quoting, and changed `tojson` to use Jinja2-compatible separator spacing.
* Changed floor division and modulo to match Jinja2 semantics.
* Changed division by zero to produce an error.
* Changed the `round` filter to use round-half-even semantics and fixed decimal rounding edge cases.
* Changed built-ins to treat booleans as numbers for Jinja2 compatibility.
* Changed the `sequence` test to classify undefined values as sequences.
* Fixed the `upper` and `lower` tests to reject non-strings and handle titlecase characters correctly.
* Fixed the `title` filter treating every ASCII punctuation character as a word boundary.  Words now start after whitespace or one of `-`, `(`, `{`, `[` and `<` as in Jinja2, so `"don't"|title` renders as `Don't` instead of `Don'T`.
* Fixed the precedence of unary minus.  Like in Jinja2, `-foo.bar` now negates `foo.bar` rather than looking up `bar` on `-foo`.
* Fixed the `format` filter accepting undefined values with strict and semi-strict undefined behavior.
* Fixed constant-folded `and` and `or` expressions returning booleans instead of preserving their operands.
* Added support for format precisions beyond Rust's formatter limit.
* Limited repeated sequence sizes to prevent excessive allocations.
* Fixed custom delimiters where a start marker overlaps a longer one (for instance `<%` and `<%%=`) sometimes picking the wrong marker.

### Features and Improvements

* Added automatic reloading of individual templates.  Loaders can now return a `TemplateSource` with an up-to-date check in addition to a plain `String`, and the environment re-invokes the loader when a template is looked up that is no longer up to date.  `path_loader` attaches a check based on the file's modification time and size.  Auto reloading is enabled by default and can be disabled with `Environment::set_auto_reload`.  Templates are reloaded through a shared reference so the environment no longer needs to be recreated or guarded by a lock.  The `memo-map` dependency was removed.
* Undefined values now remember where they were created when debug mode is enabled, and errors caused by undefined values report the expression that produced them (for instance `` `user.name` is undefined ``), including where it came from if that was elsewhere.  This adds no memory overhead to values.
* Limited the size of values shown in the referenced variables of debug info in Rust and Go.  Long strings, sequences and maps (such as the environment in the CLI) and deeply nested values are now truncated.
* Improved the selection of referenced variables in debug info in Rust.  Variables referenced before a `with` block or a filtered loop (`{% for x in seq if cond %}`) are no longer omitted when the error happens within or after it, and errors within macros no longer show variables from outside of the macro.  Variables only referenced within the bodies of declared macros are no longer shown.
* Improved the source excerpt in debug info in Rust and Go.  Spans across multiple lines are now underlined on their first line, the marker lines up with tab indented source, and errors without a location no longer point to the first line.  Rendering debug info in Rust no longer panics if the underlying writer fails.
* Reduced the size of the compiled code of `minijinja` by about 14% in a default release build.  Sorting by attribute and `groupby` are roughly twice as fast.

### Go

* Changed the MiniJinja-Go module path from `/v2` to `/v3`.
* Added `Environment.SetUnknownMethodCallback`.
* Fixed `loop.changed()` always reporting a change.
* Fixed context values converting whole-number floats into integers.
* Fixed empty iterators being incorrectly treated as non-iterable and truthy.

### Python Bindings

* The Python bindings now require Python 3.10 or later.
* Updated PyO3 to 0.29.3 and dropped the deprecated `extension-module` feature.  Building now requires maturin 1.9.4 or later.
* Significantly reduced the overhead of the Python bindings when templates access Python data.  Values are converted without probing for types through exceptions, the shape of Python objects is determined once instead of on every access, attribute names are cached and filters no longer look up whether they want the state on every call.  Renders no longer release the GIL as re-acquiring it for every callback into Python made renders orders of magnitude slower when other Python threads were busy.  On free-threaded Python renders no longer contend on a process wide lock in PyO3 and now scale with the number of threads.  Templates accessing Python data typically render 3 to 10 times faster.
* Fixed deadlocks when an environment is modified while another thread renders from it, or when it is used from within a callback during a render.  Renders now work on a snapshot of the environment and no longer serialize on a shared lock.
* Fixed Python iterators that raise during iteration looping forever.  The error is now raised from the render instead.
* Fixed large Python integers within MiniJinja's native integer range being silently rounded through `f64` conversion.
* Fixed `pass_state` not working on methods invoked from templates.
* Custom auto escape names are no longer leaked.

### JavaScript Bindings

The JavaScript bindings were largely rewritten:

* Exceptions thrown by filters, tests and functions no longer panic and permanently break the environment.  They now fail the render with an error whose `cause` is the original exception.
* Filters may now render from the same environment.  Modifying the environment while it renders raises an error instead of breaking it, and so does setting an invalid `undefinedBehavior`.
* Fixed the spelling of the `semi_strict` undefined behavior (was `semi_strct`).
* Filters, tests and functions now receive keyword arguments as a trailing object.
* Replaced the serde based value conversion.  Plain objects and maps preserve their key order, `Map`, `Set`, `Date`, `BigInt`, `Uint8Array` and typed arrays are supported, and class instances are accessed lazily with methods called on the instance.  Cyclic structures fail with an error instead of overflowing the stack.
* Maps with string keys are returned to JavaScript as plain objects instead of `Map`s, none is returned as `null` and integers outside of the safe range as `BigInt`.  Functions and objects passed in are returned unchanged.
* Added `SafeString` for strings that should not be auto escaped.  Callbacks receive safe strings as `SafeString` and can return them to bypass auto escaping.
* Errors are now raised as `TemplateError` with `kind`, `detail`, `templateName`, `line`, `range` and `templateSource` properties.
* Added `addFunction`, `removeFilter`, `removeTest`, `setAutoEscapeCallback`, `setFinalizer`, `undeclaredVariablesInTemplate` and `undeclaredVariablesInStr` as well as the `syntax` property for custom delimiters and line statements and the `pycompat` property.
* Improved the TypeScript declarations.  Callbacks and contexts are now typed and `Context`, `SyntaxConfig`, `AutoEscape` and `UndefinedBehavior` are exported.
* Callbacks wrapped with `passState` receive a `State` object to look up variables, inspect the template name and auto escape mode, and apply filters and tests.  Callbacks can throw `TemplateError` to fail with a specific error kind.
* Added optional date and time filters (`datetimeformat`, `dateformat`, `timeformat` and `now()`) in `minijinja-js/datetime` which use the native time zone support of the JavaScript runtime.
* Enabled the `rand` contrib feature (`random`, `randrange` and `lipsum`) seeded from `Math.random`.
* Enabled the `urlencode`, `loop_controls` and `unicode` features as well as the `html_entities` and `wordwrap` contrib features to match the Python bindings.
* The context argument of `renderStr`, `renderTemplate`, `renderNamedStr` and `evalExpr` is now optional.
* The npm package is now an ES module with a single wasm build and an `exports` map.  Node.js loads the wasm module synchronously (and supports `require()` on versions with `require(esm)`), browsers, bundlers, Deno and Bun load it with top-level await.  The `minijinja-js/init` entry point allows initializing the module manually.  The `dist/node`, `dist/web` and `dist/bundler` paths are gone.  The package is now about a quarter of its previous size.
* Removed the `fragile` and `serde-wasm-bindgen` dependencies and updated `wasm-bindgen` to 0.2.129.

### Contrib

* Switched the date and time filters from `time`/`time-tz` to Jiff.  Custom formats now use `strftime`-style syntax instead of `time` format descriptions.  With the `timezone` feature, time zones are looked up through the system time zone database when available.  The `datetime` feature no longer depends on `serde`.
* Added `minijinja_contrib::rand::set_seed_source` to provide seeds for the random functions on platforms without a source of randomness.

### CLI

* The REPL now shows `undefined` for expressions that evaluate to undefined.
* Substantially reduced the dependencies of the CLI.  `clap`, `rustyline` and the `serde` based data format crates were replaced by `argument`, `miniline` and `deser`.  Fig completions are no longer supported.  The minimum supported Rust version of the CLI is now 1.88.



---

# Updating to MiniJinja 3

MiniJinja 3 aligns the value model more closely with Jinja2 and makes `serde`
optional.  The changes below may require updates when moving from MiniJinja 2.

## Removed Deprecated Rust APIs

APIs deprecated before MiniJinja 3 have been removed:

* Replace `Template::render_and_return_state` with `Template::render_captured`
  and access the output and state through the returned `Captured` value.
* Replace `Template::render_to_write` with `Template::render_captured_to`.
* Replace `Template::eval_to_state` with `Template::render_captured`. To discard
  output, use `render_captured_to` with `std::io::sink()`.
* Replace the `filters::Filter` and `tests::Test` aliases with
  `functions::Function`, and `tests::TestResult` with `value::FunctionResult`.
* Replace `value::intern` with `Arc::<str>::from`. The no-op `key_interning`
  Cargo feature has also been removed.
* Remove the no-op `loader` Cargo feature from dependency declarations. Loader
  APIs remain available unconditionally.

## Template Loaders

`Environment::set_loader` is now generic over the returned source, which can be
a `String` or a `TemplateSource`.  Loaders that return `Ok(Some(string))`
continue to work, but closures that rely on inference through `.into()` or only
ever return `Ok(None)` need an explicit type:

```rust
// Old
env.set_loader(|name| Ok(Some("...".into())));
env.set_loader(|_| Ok(None));

// New
env.set_loader(|name| Ok(Some("...".to_string())));
env.set_loader(|_| Ok(None::<String>));
```

`path_loader` now returns a `TemplateSource` which carries an up-to-date check.
Auto reloading is enabled by default, so templates loaded through `path_loader`
are reloaded individually when they change on disk.  Every template lookup now
performs a `stat` call; to restore the old behavior of loading each template
only once, disable auto reloading (for instance outside of debug builds):

```rust
let mut env = Environment::new();
env.set_loader(path_loader("templates"));
env.set_auto_reload(cfg!(debug_assertions));
```

## Removed `minijinja-autoreload`

The `minijinja-autoreload` crate has been discontinued as reloading templates is
now built into MiniJinja and works through a shared reference.  There is no
more need for a lock or a guard around the environment:

```rust
// Old
let reloader = AutoReloader::new(|notifier| {
    let mut env = Environment::new();
    env.set_loader(path_loader("templates"));
    notifier.watch_path("templates", true);
    Ok(env)
});
let env = reloader.acquire_env()?;
let tmpl = env.get_template("index.html")?;

// New
let mut env = Environment::new();
env.set_loader(path_loader("templates"));
let tmpl = env.get_template("index.html")?;
```

The other features of the crate map as follows:

* `Notifier::set_callback`: attach a check to the template with
  `TemplateSource::with_uptodate_check` in a custom loader.
* `Notifier::request_reload` and fast reloading: call
  `Environment::clear_templates`, or attach an up-to-date check that observes
  an `AtomicBool` or a counter that you change to request a reload.
* Recreating the entire environment (for instance because globals are loaded
  from a file): keep the environment in an `RwLock<Arc<Environment<'static>>>`
  and replace it when needed.  Renders clone the `Arc` and do not hold the
  lock while rendering:

```rust
static ENV: RwLock<Option<Arc<Environment<'static>>>> = RwLock::new(None);

fn get_env() -> Arc<Environment<'static>> {
    ENV.read().unwrap().clone().expect("environment not initialized")
}

fn reload_env() {
    *ENV.write().unwrap() = Some(Arc::new(create_env()));
}
```

## Formatting API

The formatting helper and its style enum are no longer exported from the crate
root. The helper was also renamed from `format_filter` to `format`, since it
supports both the built-in `format` filter and Python-style `str.format()`:

```rust
// Old
use minijinja::{format_filter, FormatStyle};

// New
use minijinja::formatting::{format, FormatStyle};
```

The `formatting` module is available when the `builtins` feature is enabled.

## Mutable Execution State

MiniJinja now uses mutable execution state for all dynamic calls.  Registered
functions, filters, and tests can still take `&State` when they only inspect the
render, or take `&mut State` as their first parameter when they need to modify
render-local data or perform nested calls:

```rust
fn inspect(state: &State, value: Value) -> Value {
    // Shared callbacks continue to work.
    value
}

fn count(state: &mut State, value: Value) -> Value {
    let calls = state.get_or_insert_extension::<usize>(0);
    *calls += 1;
    value
}
```

The erased calling APIs now have a single mutable path.  Update custom
`Object::call` and `Object::call_method` implementations, as well as direct
`Value::call` and `Value::call_method` invocations, to pass `&mut State`.
`State::call_macro`, `State::apply_filter`, and `State::perform_test` likewise
require mutable state.  With `Captured`, use `with_state_mut`:

```rust
let mut captured = template.render_captured(context)?;
let result = captured.with_state_mut(|state| state.call_macro("render", &[]))?;
```

State mutation no longer uses interior mutability.  `State::set_temp` now
requires `&mut State`, and `State::get_or_set_temp_object` was removed.  Replace
object temps with `get_extension`, `get_extension_mut`, or
`get_or_insert_extension`, which provide render-local typed Rust storage without
wrapping data in `Value` or a mutex.  Named temps remain available for data that
needs to be represented as a `Value`.  Extensions persist through includes,
blocks, and macro calls.

Custom formatters and unknown-method callbacks now receive `&mut State` so they
can use the same mutable facilities.

## Whitespace Settings

The `trim_blocks`, `lstrip_blocks` and `keep_trailing_newline` settings moved
from `Environment` into the `SyntaxConfig`.  The syntax config builder,
`Environment::set_syntax` and `Environment::syntax` are now always available:

```rust
// Old
env.set_trim_blocks(true);
env.set_lstrip_blocks(true);
env.set_keep_trailing_newline(true);

// New
use minijinja::syntax::SyntaxConfig;

env.set_syntax(
    SyntaxConfig::builder()
        .trim_blocks(true)
        .lstrip_blocks(true)
        .keep_trailing_newline(true)
        .build()
        .unwrap(),
);
```

To change a single setting while retaining the rest of the current
configuration, use `SyntaxConfig::to_builder`:

```rust
let syntax = env.syntax().to_builder().trim_blocks(true).build().unwrap();
env.set_syntax(syntax);
```

The getters moved as well: use `env.syntax().trim_blocks()` instead of
`env.trim_blocks()`.  Note that setting a syntax config that was created
with `SyntaxConfig::builder()` also resets the whitespace settings to their
defaults.

For users of the `unstable_machinery` feature, `WhitespaceConfig` was removed
and `parse` and `tokenize` no longer take a separate whitespace config.

## Custom Syntax Always Available

The `custom_syntax` feature was removed.  Custom delimiters, line statements
and line comments are now always available and no longer pull in the
`aho-corasick` dependency.  Remove `"custom_syntax"` from the features of
`minijinja` in your `Cargo.toml`.

## Custom Auto Escaping

`AutoEscape::Custom` now holds a `Cow<'static, str>` instead of a
`&'static str`.  This permits custom formats with names determined at runtime
without leaking strings.  As a result `AutoEscape` no longer implements `Copy`
and `State::auto_escape` returns `&AutoEscape`:

```rust
// Old
env.set_auto_escape_callback(|_| AutoEscape::Custom("latex"));
match state.auto_escape() {
    AutoEscape::Custom("latex") => { /* ... */ }
    _ => { /* ... */ }
}

// New
env.set_auto_escape_callback(|_| AutoEscape::Custom("latex".into()));
match state.auto_escape() {
    AutoEscape::Custom(name) if name == "latex" => { /* ... */ }
    _ => { /* ... */ }
}
```

## Go Module Path

MiniJinja-Go now uses the major-version module path
`github.com/mitsuhiko/minijinja/minijinja-go/v3`.  Update Go imports from `/v2`
to `/v3`.  Its tuple values and collection rendering follow the same new
semantics described below.  Most other changes of this document do not apply
to the Go implementation.

## Optional and Explicit Serde Support

The `serde` feature now controls the `serde` dependency and is disabled by
default.  You can enable it explicitly if you need to use the Serde based
conversions but it might be unnecessary for most users.  The main rendering
APIs, `context!`, and `args!` now convert values through `Into<Value>` rather
than using Serde.

The `deserialization` feature was removed and folded into `serde`.  Replace
`features = ["deserialization"]` with `features = ["serde"]`.  The `json`
feature no longer enables `serde`: `tojson` and JSON auto escaping use a
built-in serializer.  If you relied on `json` to enable Serde support you need
to enable the `serde` feature explicitly.

Serde conversion must be requested with the `minijinja::value::Serde` wrapper:

```rust
use minijinja::value::{Serde, Value};

let value = Value::from(Serde(&custom_data));
let output = template.render(Serde(&custom_context))?;
let context = minijinja::context!(data => Serde(&custom_data));
```

The same wrapper deserializes function arguments into Rust types:

```rust
use minijinja::value::Serde;

fn dirname(path: Serde<std::path::PathBuf>) -> String {
    path.display().to_string()
}
```

The new `Serde` type replaces the former `ViaDeserialize` argument wrapper.

`Value::from_serialize` has been removed. Replace it with the explicit `Serde`
wrapper:

```rust
// Old
let value = Value::from_serialize(&custom_data);

// New
let value = Value::from(Serde(&custom_data));
```

The `Serde` wrapper is unavailable when the `serde` feature is disabled.

`context!` and `args!` consume expressions passed through native conversions via
`Value::from`.  You can pass a reference where a supported native value should
be cloned, or use `Serde(&value)` for borrowed Serde data.

Collecting an iterator into `Value` now always creates a sequence, including
when the items are tuples.  Use `Value::from_pairs(iter)` to explicitly create a
map from key-value pairs.

## Tuples

Tuple literals now produce a distinct `Tuple` value instead of a `Vec<Value>`.
Code that downcast tuple expressions to `Vec<Value>` must downcast to `Tuple` or
use the generic sequence APIs.  Tuples still report `ValueKind::Seq` and support
normal sequence iteration and indexing.

Rust tuples passed through `Value::from` or explicit Serde conversion are also
preserved as tuples.  Tuple concatenation, repetition, and slicing return tuples,
while combining a list and a tuple with `+` is an error as it is in Python.

For the Python bindings, Python tuples now remain tuples.  The JavaScript
binding represents evaluated tuples as arrays while retaining tuple rendering
inside templates.

## Value Rendering

Debug representations of strings, sequences, and maps now use Python-style
quoting.  This primarily changes nested rendering from double quotes to single
quotes where possible.  The `tojson` filter now inserts spaces after commas and
colons to match Jinja2's default `json.dumps` output as this divergence has
caused some unnecessary failures in conformity tests that some people use.

## Template Behavior

A number of operators, filters and tests now follow Jinja2 more closely.  These
changes apply to Rust and Go and therefore also to the Python and JavaScript
bindings.  Templates that relied on the old behavior render differently:

* Floor division (`//`) and modulo (`%`) now use Python's flooring semantics
  instead of Euclidean division.  The result only differs for negative
  divisors: `7 // -2` is now `-4` (was `-3`) and `7 % -2` is now `-1` (was
  `1`).
* Division by zero is now an error for `/`, `//` and `%` alike.  Previously
  float division produced `inf` or `nan` (for instance `1 / 0`).
* The `round` filter rounds half to even like Python: `2.5|round` is now
  `2.0` (was `3.0`) and `0.125|round(2)` is `0.12`.
* Booleans are treated as numbers by built-ins: `true is number` is now true
  and `sum` accepts booleans (`[true, true]|sum` is `2`).
* `undefined is sequence` is now true, as `Undefined` is iterable in Jinja2.
* The `upper` and `lower` tests ignore uncased characters and require at least
  one cased character: `'FOO 1' is upper` is now true while `'' is upper`
  is false.  Non-strings are no longer converted to strings and always fail
  the test.
* The `title` filter only starts new words after whitespace and `-`, `(`,
  `{`, `[` and `<`, so `"don't"|title` renders as `Don't` (was `Don'T`).
* Unary minus applies to the whole postfix expression: `-foo.bar` negates
  `foo.bar` instead of looking up `bar` on `-foo`.  Filters and tests still
  apply to the negated value (`-1|abs` is `1`).
* Repeating a sequence (`[1] * n`) fails if the result would exceed 100
  million items, matching the existing limit on repeated strings.
* With strict and semi-strict undefined behavior the `format` filter no longer
  accepts undefined values.

## Iteration and Invalid Values

Iterators can report failures by yielding invalid values (for instance a
Python iterator that raises).  Previously only `{% for %}` loops checked for
these while filters such as `list`, `join` or `sort`, the `in` operator,
unpacking and serialization treated them like regular items.  All of these now
fail with the original error.  If you consume `Value::try_iter` in your own
filters or functions, use `ValueIter::checked` to get the same behavior:

```rust
let mut items = Vec::new();
for item in value.try_iter()?.checked() {
    items.push(item?);
}
```

## JSON Serialization

The `tojson` filter and JSON auto escaping use a built-in serializer instead of
`serde_json`.  The output is the same except for the following:

* Invalid values fail the serialization instead of being emitted as `null`.
  Undefined and none values, as well as non-finite floats, are still
  serialized as `null`.
* Floats are formatted like recent versions of `serde_json` do, which uses an
  explicit exponent sign (`1e+16` instead of `1e16`).

## Keyword Arguments

`Value`, `&Value`, `&[Value]`, and `Rest<Value>` function arguments no longer
accept the internal keyword-argument map.  You now need to use an explicit
`Kwargs` parameter for normal keyword arguments.  Variadic forwarding functions
can use `Rest<ValueOrKwargs>` and call `into_values()` before manually splitting
or forwarding the arguments.

## Date and Time Filters in `minijinja-contrib`

The `datetimeformat`, `dateformat` and `timeformat` filters and the `now()`
function now use [Jiff](https://docs.rs/jiff) instead of `time` and `time-tz`.
The `datetime` feature also no longer pulls in `serde`.

Custom formats now use `strftime`-style syntax instead of the format
descriptions of the `time` crate.  This affects the `format` argument as well
as the `DATETIME_FORMAT`, `DATE_FORMAT` and `TIME_FORMAT` globals:

```jinja
{# Old #}
{{ value|datetimeformat(format="[year]-[month]-[day] [hour]:[minute]") }}

{# New #}
{{ value|datetimeformat(format="%Y-%m-%d %H:%M") }}
```

The named formats (`short`, `medium`, `long`, `full`, `iso` and `unix`) are
unchanged.  See the [`strtime`
documentation](https://docs.rs/jiff/latest/jiff/fmt/strtime/) for the
supported directives.

The accepted inputs changed as well:

* Unix timestamps and ISO 8601 strings work as before.  Strings can now also
  carry a time zone annotation (for instance
  `2023-06-24T16:37:22-04:00[America/New_York]`), which is honored when the
  `timezone` feature is enabled and `tz` is `"original"`.
* Sequences of integers (the non human-readable Serde representation of
  `time` values, for instance `[2023, 175]` for a date) are no longer
  accepted.  Pass values as ISO 8601 strings or Unix timestamps instead, or
  pass Jiff or `chrono` values through `value::Serde`, both of which serialize
  to ISO 8601 strings.

With the `timezone` feature, time zones are looked up through Jiff which uses
the time zone database of the operating system when available and falls back to
a bundled copy on platforms without one (such as Windows and WASM).
Previously the database was always compiled into the binary, so results can
differ slightly if the system database is outdated.

## Python Bindings

* Python 3.10 or later is required.  Building from source requires maturin
  1.9.4 or later.
* Renders no longer release the GIL.  Re-acquiring it for every callback into
  Python made renders orders of magnitude slower when other threads were busy.
  Other Python threads still run while the render calls back into Python, but
  a long render that does not call into Python blocks them until it finishes.
  Free-threaded builds of Python are unaffected and renders scale with the
  number of threads there.
* Renders work on a snapshot of the environment.  Modifying the environment
  from another thread or from within a callback no longer deadlocks, but the
  change only becomes visible to renders started afterwards.
* Exceptions raised by Python iterators during a render are now raised from
  the render instead of being skipped (which could loop forever).
* Tuples remain tuples when passed through templates (see above).

## JavaScript Bindings

The JavaScript bindings were largely rewritten.

The npm package is now a single ES module with an `exports` map and the
`dist/node`, `dist/web` and `dist/bundler` paths are gone.  Import from
`minijinja-js` in all environments and drop the explicit initialization:

```javascript
// Old
import init, { Environment } from "minijinja-js/dist/web";
await init();

// New
import { Environment } from "minijinja-js";
```

In Node.js the wasm module is loaded synchronously and `require()` works on
versions that support `require(esm)`.  Browsers, bundlers, Deno and Bun load it
with top-level await.  If you need to control how the wasm module is loaded,
use the `minijinja-js/init` entry point which exports `init` and `initSync`.

Value conversion no longer goes through Serde, which changes what callbacks and
`evalExpr` receive:

* Keyword arguments are passed to filters, tests and functions as a trailing
  plain object (previously a `Map`):

  ```javascript
  env.addFilter("repeat", (value, times, { sep = "" } = {}) =>
    Array(times).fill(value).join(sep)
  );
  ```

  Callbacks that take a variable number of positional arguments need to be
  aware that the last argument might be this object.
* Maps with only string keys are returned as plain objects instead of `Map`s.
  Other maps are still returned as `Map`s.
* None is returned as `null` and undefined as `undefined`.
* Integers outside of the safe integer range are returned as `BigInt`s.
* Objects and functions passed in from JavaScript are returned unchanged.
  Class instances are no longer copied into maps but accessed lazily, so
  getters work and methods are called on the instance.
* `Date`s are converted to ISO 8601 strings, `Map`, `Set`, `BigInt`,
  `Uint8Array` and typed arrays are supported, and cyclic structures fail with
  an error.

Errors are now raised as `TemplateError` (with `kind`, `detail`, `line` and
other properties) and exceptions thrown by callbacks fail the render with the
original exception as `cause` instead of breaking the environment.  Modifying
the environment while it renders, for instance from within a filter, now
raises an error.  The semi-strict undefined behavior is now spelled
`"semi_strict"` (was `"semi_strct"`).

# Updating to MiniJinja 2

MiniJinja 2.0 is a major update to MiniJinja that changes a lot of core
internals and cleans up some APIs.  In particular it resolves some limitations
in the engine in relation to working with dynamic objects, unlocks potentials
for future performance improvements and enhancements.  This document helps with
upgrading to that version.

## Syntax Config

If you want to use custom delimiters, the way to configure this was slightly
changed to enable future improvements to this feature.

**Old:**

```rust
use minijinja::{Environment, Syntax};

let mut env = Environment::new();
env.set_syntax(minijinja::Syntax {
    block_start: "{".into(),
    block_end: "}".into(),
    variable_start: "${".into(),
    variable_end: "}".into(),
    comment_start: "{*".into(),
    comment_end: "*}".into(),
})
.unwrap();
```

**New:**

```rust
use minijinja::{Environment, syntax::SyntaxConfig};

let mut env = Environment::new();
env.set_syntax(
    SyntaxConfig::builder()
        .block_delimiters("{", "}")
        .variable_delimiters("${", "}")
        .comment_delimiters("{*", "*}")
        .build()
        .unwrap(),
);
```

## Iterators

In MiniJinja 1.x you could create iterators with the `Value::from_iterator`
function.  That same function is now called `Value::make_one_shot_iterator` and
the use is _discouraged_.  Instead most uses should instead use
`Value::make_iterable` which takes a function returning an iterator.  This has
the advantage that the value can be iterated over multiple times.

**Old:**

```rust
let value = Value::from_iterator(1..10);
```

**New Preferred:**

```rust
let value = Value::make_iterable(|| 1..10);
```

Additionally you can now also make iterables that borrow from other values
by using `Value::make_object_iterable`:

```rust
let value = Value::make_iterable(vec![1, 2, 3], |obj| {
    Box::new(obj.iter().map(|x| Value::from(*x * 2)))
});
```

## Objects

The largest change is the new object systems.  In MiniJinja 2, Objects are now
using an entire new trait.  (`Object`, `SeqObject` and `StructObject`) were
replaced by a single trait called `Object`.  It is however a completely new trait
unrelated to the old one, though it retains some common ideas.

In a nutshell:

* All method use `&Arc<Self>` instead of `&self` as receiver.  This allows one
  to clone out of the object when needed.
* `Object::kind` is gone and was replaced with `Object::repr` in spirit
* All trait methods are directly on the `Object` trait and the `StructObject`
  and `SeqObject` functionality is moved onto the object trait.
* Formatting is done via `Object::render` rather than `fmt::Display`.
* `fmt::Debug` is required in all cases now.
* Iteration now is implemented via `Object::enumerate`.

When working with objects of an unknown type, you can use the new `DynObject`
struct which is a type erased box over `Arc<Object>`.  `Value::as_object` now
returns an `Option<&DynObject>` compared to previously an `Option<&dyn Object>`
as an example.  The `DynObject` can be cheaply cloned which bumps the reference
count.

On the value type, the object related APIs were changed a bit to better
accommodate for the new trait:

* `Value::as_struct` was removed, use `Value::as_object` instead.
* `Value::as_seq` was removed, use `Value::as_object` instead.
* `Value::as_object` now returns a `Option<&DynObject>`.
* `Value::downcast_object` was added which returns an `Option<Arc<T>>`
* `ValueKind` is now non exhaustive and has more variants.

### Structs and Maps

Objects can now directly implement structs and maps.  That gives them greater
flexibility.  Because the receiver is an `Arc<Self>` we can also efficiently
borrow from them.

```rust
#[derive(Debug)]
struct User {
    username: String,
    roles: Vec<String>,
}
```

**Old:**

```rust
use minijinja::value::{Value, StructObject};

impl StructObject for User {
    fn get_field(&self, field: &str) -> Option<Value> {
        Some(match field {
            "username" => Value::from(&self.username),
            "roles" => Value::from(self.roles.clone()),
            _ => return None,
        })
    }

    fn static_fields(&self) -> Option<&'static [&'static str]> {
        Some(&["username", "roles"])
    }
}

let user = Value::from_struct_object(User { ... });
```

**New:**

The big changes are that `get_value` is now used instead of `get_field` and the
field that is looked up is a `&Value`.  To match on a string we need to call
`as_str()` on it.  For the `roles` here we can keep using the old pattern, or
use the more efficient `Value::make_object_iterable` which can borrow from the
object and make a lazy iterable.  For iteration an `Enumerator::Str` over all
keys is returned from `Object::enumerate`.

```rust
use std::sync::Arc;
use minijinja::value::{Value, Object, Enumerator};

impl Object for User {
    fn get_value(self: &Arc<Self>, field: &Value) -> Option<Value> {
        Some(match field.as_str()? {
            "username" => Value::from(&self.username),
            "roles" => Value::make_object_iterable(self.clone(), |o| {
                Box::new(o.roles.iter().map(Value::from))
            }),
            _ => return None,
        })
    }

    fn enumerate(self: &Arc<Self>) -> Enumerator {
        Enumerator::Str(&["foo", "bar"])
    }
}

let value = Value::from_object(User { ... });
```

### Sequences

Sequences are now also just an `Object`.

```rust
#[derive(Debug)]
struct SimpleDynamicSeq([char; 4]);
```

**Old:**

```rust
use minijinja::value::SeqObject;

impl SeqObject for SimpleDynamicSeq {
    fn get_item(&self, idx: usize) -> Option<Value> {
        self.0.get(idx).copied().map(Value::from)
    }

    fn item_count(&self) -> usize {
        4
    }
}

let value = Value::from_seq_object(SimpleDynamicSeq(...));
```

**New:**

Because the default object representation is a `Map`, we need to
change it to `ObjectRepr::seq` in the `repr` method.  As sequences
iterate over their values, we can use the convenient `Enumerator::Seq`
enumerator which instructs the engine to sequentially iterate over
the object from `0` to the given `length`.  Otherwise the interface
is the same as with the map above, which means that rather than
implementing `get_item` you now also implement `get_value` which
replaces it.  To match over the index, use `as_usize()` on the value.

```rust
use minijinja::value::{Object, ObjectRepr, Enumerator, Value};

#[derive(Debug)]
struct SimpleDynamicSeq([char; 4]);

impl Object for SimpleDynamicSeq {
    fn repr(self: &Arc<Self>) -> ObjectRepr {
        ObjectRepr::Seq
    }

    fn get_value(self: &Arc<Self>, idx: &Value) -> Option<Value> {
        self.0.get(idx.as_usize()?).copied().map(Value::from)
    }

    fn enumerate(self: &Arc<Self>) -> Enumerator {
        Enumerator::Seq(self.0.len())
    }
}

let value = Value::from_object(SimpleDynamicSeq(...));
```

### Methods, Callables and Rendering

The interface for callables is largely unchanged other than the new
receiver.

**Old:**

```rust
use minijinja::{Error, ErrorKind};
use minijinja::value::Object;

#[derive(Debug)]
struct Markdown(String);

impl fmt::Display for Markdown {
    fn fmt(&self, f: &mut fmt::Formatter) -> fmt::Result {
        write!(f, "{}", &self.0)
    }
}

impl Object for Markdown {
    fn call_method(
        &self,
        _state: &State,
        name: &str,
        args: &[Value],
    ) -> Result<Value, Error> {
        if name == "render" {
            // assert no arguments
            from_args(args)?;
            Ok(Value::from(render_markdown(&self.0)))
        } else {
            Err(Error::new(
                ErrorKind::UnknownMethod,
                format!("object has no method named {name}"),
            ))
        }
    }
}
```

**New:**

The replacement for `fmt::Display` is the new `Object::render` method.
If you implement it, it overrides the implied default.  Additionally
if you leave out the error message in the `UnknownMethod` error the
engine provides a useful one by default.

```rust
use minijinja::{Error, ErrorKind};
use minijinja::value::Object;

#[derive(Debug)]
struct Markdown(String);

impl Object for Markdown {
    fn call_method(
        self: &Arc<Self>,
        _state: &State,
        name: &str,
        args: &[Value],
    ) -> Result<Value, Error> {
        if name == "render" {
            from_args(args)?;
            Ok(Value::from(render_markdown(&self.0)))
        } else {
            Err(Error::from(ErrorKind::UnknownMethod))
        }
    }

    fn render(&self, f: &mut fmt::Formatter) -> fmt::Result {
        write!(f, "{}", &self.0)
    }
}
```

## Stack Ref

The old `minijinja-stack-ref` module was removed as it can no longer accommodate the
new object model.  However that module largely is no longer useful as the new object
system is powerful enough to support it _for the most part_.  While it's not possible
any more to return references to objects on the stack, you can now trivially work with
reference counted externally held objects which should resolve a lot of the needs for
the stack-ref module.

For examples of how to do that, look at the new
[`object-ref`](https://github.com/mitsuhiko/minijinja/tree/main/examples/object-ref)
example that is modelled after the old
[`stack-ref`](https://github.com/mitsuhiko/minijinja/tree/1.0.16/examples/stack-ref)
example where you can see the differences between the two.

## Lazy Iterables

With MiniJinja 2 various things that were previously sequences, are now just iterables.
For instance using `|reverse` will only return an iterable, not a sequence.  This means
that you cannot index into this for instance.  On the other hand it performs better
and more efficiently.  The same is now true for slicing into things that are not strings
with the `[:]` operator.

If you do still want a list, you can force it into a list with the `|list` operator.
