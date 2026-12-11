# ocamlformat 0.29.0 (from 0.28.1): what changed

This is the project changelog for 0.29.0 with pull request numbers and author handles removed (some may remain). It says what changed, not how. Library code is under `lib/` and `vendor/`; the formatter is run on OCaml files with the profiles `default`, `janestreet`, `ocamlformat` and `ahrefs`.

# Changelog

Items marked with an asterisk (\*) are changes that are likely to format
existing code differently from the previous release when using the default
profile. This started with version 0.26.0.

## 0.29.0

### Highlight

- \* Support OCaml 5.5 syntax
  The update brings several tiny changes, they are listed below.

- \* Update Odoc's parser to 3.0
  The indentation of code-blocks containing OCaml code is reduced by 2 to avoid
  changing the generated documentation. The indentation within code-blocks is
  now significative in Odoc and shows up in generated documentation.

### Added

- Added option `letop-punning` to control whether
  punning is used in extended binding operators.
  For example, the code `let+ x = x in ...` can be formatted as
  `let+ x in ...` when `letop-punning=always`. With `letop-punning=never`, it
  becomes `let+ x = x in ...`. The default is `preserve`, which will
  only use punning when it exists in the source.
  This also applies to `let%ext` bindings.

- Support the unnamed functor parameters syntax in module types
  ```ocaml
  module type F = ARG -> S
  ```
  The following lines are now formatted as they are in the source file:
  ```ocaml
  module M : (_ : S) -> (_ : S) -> S = N
  module M : S -> S -> S = N
  (* The preceding two lines are no longer turned into this: *)
  module M : (_ : S) (_ : S) -> S = N
  ```

### Fixed

- Fix dropped comment in `(function _ -> x (* cmt *))`

- \* `cases-matching-exp-indent=compact` does not impact `begin end` nodes that
  don't have a match inside.
  ```ocaml
  (* before *)
  begin match () with
  | () -> begin
    f x
  end
  end
  (* after *)
  begin match () with
  | () -> begin
      f x
    end
  end
  ```

- `Ast_mapper` now iterates on *all* locations inside of Longident.t,
  instead of only some.

- Remove line break in `M with module N = N (* cmt *)`

### Internal

- Added information on writing tests to `CONTRIBUTING.md`

### Changed

- indentation of the `end` keyword of a `begin ... end` match-case body is
  now always at least 2 (it lines up with the body, not with the `|`):
  ```ocaml
  (* before *)
  begin match () with
  | () -> begin
    f x
  end
  end
  (* after *)
  begin match () with
  | () -> begin
      f x
    end
  end
  ```

- \* use shortcut `begin end` in `match` cases and `if then else` body.
  When the body of a match case (or of a `then` / `else` branch) is
  `begin match ... end` (or `begin if ... end`, or `begin try ... end`, see
  below), the body starts on a new
  line after `->`, is printed with the shortcut `begin match E with` on one
  line, the cases of the inner match are aligned with `begin`, and `end` is
  on its own line, aligned with `begin`, even when everything else would fit
  on one line. Example (default profile, `exp-grouping=preserve`):
  ```ocaml
  (* before *)
  match x with
  | A -> begin match B with A -> foo end
  | A -> begin
      match B with
      | A -> foo
      | B -> foo
    end
  (* after *)
  match x with
  | A ->
      begin match B with A -> foo
      end
  | A ->
      begin match B with
      | A -> foo
      | B -> foo
      end
  ```
  The same applies with a `when` guard and inside `if`:
  `| _ when c -> begin if a then b end` becomes
  `| _ when c ->` / `    begin if a then b` / `    end` (three lines).
  `begin try ... with ... end` as a match-case body gets the same shortcut:
  `begin try` on the line after `->`, the body of the `try` (when it does
  not fit after `begin try`) on the next lines indented 2 more than
  `begin`, and `with` and `end` aligned with `begin`:
  ```ocaml
  match k with
  | Some key ->
      begin try
        match find_binding_in_table key table with
        | First_kind value -> process_first_kind_of_value value
        | Second_kind -> fallback_value_for_second_kind
      with Not_found -> default_value
      end
  | None -> default_value
  ```
  (0.28.1: `| Some key -> begin` / `      try` / ... / `    end`).
  A `begin match ... end` that is not the body of a match case or of an
  `if` branch (for example `let () = begin match foo with Bar -> snoo end`,
  or `map x begin fun x y z -> y end`) keeps the 0.28.1 layout.

- \* Set the `ocaml-version` to `5.4` by default
  The main difference is that the `effect` keyword is recognized without having
  to add `ocaml-version=5.3` to the configuration.
  In exchange, code that use `effect` as an identifier must use
  `ocaml-version=5.2`.

- The work to support OCaml 5.5 come with several improvements:
  + Improve the indentation of `let structure-item` with the
    `[@ocamlformat "disable"]` attribute.
    `let structure-item` means `let module`, `let open`, `let include` and
    `let exception`.
  + `(let open M in e)[@a]` is turned into `let[@a] open M in e`.
  + Long `let open ... in` no longer exceed the margin.
  + Improve indentation of `let structure-item` within parentheses:
    ```ocaml
    (* before *)
    (let module M = M in
    M.foo)
    (* after *)
    (let module M = M in
     M.foo)
    ```

#
# Details the 0.29.0 test suite relies on

The changelog above is terse. The points below spell out behaviour that our
copy of the 0.29.0 test suite (`test/passing`) checks byte for byte and that
the changelog does not show. Examples use the default profile unless stated.

## OCaml 5.5 syntax: what must be added to the parsers

The vendored parsers shipped in `vendor/` (`parser-standard`,
`parser-extended`) are those of 0.28.1 and do **not** accept the syntax
below; you have to extend them (grammar, parse tree, AST mapper/printer)
and the formatter. Constructs used by the tests:

- Local structure items in expressions (`let ... in`), besides the existing
  `let module`, `let open` and `let exception`:
  `let type t = A | B in e`, `let type t = .. in e`, `let type t += A in e`,
  `let class c = object ... end in e`, `let class type ct = object ... end in e`,
  `let external f : 'a -> 'a = "%identity" in e`, `let module rec M = ... in e`
  and a floating attribute `let [@@@warning "-unused-var"] in e`.
  When they fit, they are laid out like `let module`: `let type t = A in` on
  one line, then the body on the next line at the same indentation. When the
  item spans several lines, `in` goes on its own line after a multi-line
  `let type` (e.g. one constructor per line), but right after the closing
  `end` of a multi-line `let class c = object ... end` (`    end in`), in
  every profile.
- External types: `type t = external "name"` (in structures and signatures).
  The name is printed as an ordinary double-quoted string literal: a `"..."`
  literal keeps its escapes as written (`external "\003"` stays
  `external "\003"`), and a quoted string `{id|...|id}` is turned into a
  `"..."` literal with its contents escaped (a backslash becomes `\\`, so
  `external {a|\\|a}` is printed `external "\\\\"`).
- Module-dependent function types and parameters (modular explicits):
  the type `(module M : S) -> M.t` (and `(module M : S with type a = a) -> ...`),
  function parameters `fun (module M : S) (x : M.t) -> ...` and
  `let f (module M : S) x = ...`, and module arguments `f (module Int) x`.
  A parameter `(module M : S)` keeps this form; the older
  `((module M) : (module S))` form is also kept as written.
  Long ones break like other arrow types:
  ```ocaml
  let f :
      fooooooooooooooooooooooooooooooooooooo ->
      (module M : S
        with type foo = foooooooooooooooooooooooooooooooooooooo
         and type foo = foooooooooooooooooooooooooooooooooooooo) -> fooo =
    f
  ```
  Comments in a module-dependent arrow type: comments inside the parentheses
  stay where they are (`(module (* x *) M (* y *) : (* z *) S)`), a comment
  between the closing `)` and `->` is moved after `->`, and every comment
  after `->` goes on its own line before the result type (the moved one
  first). When `(module M : S)` does not fit, it breaks after `:`; a comment
  that followed `:` goes on the next line, indented 2 more than `(module`,
  and the module type then starts on the following line at the column of
  `(module`. Default profile:
  ```ocaml
  (* input *)
  let g :
      (* p *)
      (module (* x *) Mod (* y *) : (* z *) Sig) (* w *) ->
      (* r *)
      t =
    g
  (* output *)
  let g :
      (* p *)
      (module (* x *) Mod (* y *) : (* z *) Sig) ->
      (* w *)
      (* r *)
      t =
    g
  ```
  and with a long parameter (`(module (* x *) Long_module_name (* y *) :`
  / `  (* z *)` / `Long_signature_name) ->` at the type's indentation, then the
  two comments and the result type on their own lines). In the profiles that
  put `->` at the start of the line (`janestreet`, `ocamlformat`) the moved
  comment follows `->` on the same line (`-> (* w *)`) and the remaining
  comments and the result type are aligned under it.
- Polymorphic parameters: `let poly1 (id : 'a. 'a -> 'a) = ...` and
  `fun (id : 'a. 'a -> 'a) -> ...`.
- `object ... end` (with or without `%ext`) is now a simple expression: it is
  no longer wrapped in parentheses, e.g. `f object end`, `f object%js end`,
  and a let-bound or argument object prints as
  ```ocaml
  object
    method one = 1
  end
  ```
  instead of `(object` / `   method one = 1` / `end)`.
- A labelled argument whose value is a constraint on the same name is punned:
  `f ~y:(y : int)` is printed `f ~(y : int)`.
- Unnamed functor parameters (see "Added" above) are printed as in the
  source, also in `.mli` files and with `with` constraints:
  `module Simple : (Parameters with type update_result := state) -> S`
  (never `(_ : Parameters with ...) -> S`), and `module type S = S -> S -> S`,
  `module type S = (S -> S) -> S`, `module type S = (S -> S) [@foo] -> S`.
  Generative parameters are kept separate:
  `module F2 : () -> () -> () -> functor () () -> () -> sig end = F1`
  (0.28.1 merged the first ones into `() () () ->`).

## `let` structure items and attributes

- `(let module M = M in e)[@a]`, `(let open M in e)[@a]` and
  `(let exception E in e)[@a]` become `let[@a] module M = M in e`,
  `let[@a] open M in e`, `let[@a] exception E in e` (no parentheses). The
  vendored parsers must accept an attribute right after `let` in these forms.
  Example: `M.f ((let open M in x) [@attr])` is printed
  ```ocaml
  M.f
    (let[@attr] open M in
     x)
  ```
  Inside an extension: `[%foo let[@foo] module M = M in ()]`.
- An attribute attached to the item itself is now separated by a space:
  `let exception [@a] E in`, `let module [@a] X = Y in`,
  `let open%foo [@foo] M in` (0.28.1 printed `exception[@a]`, `open%foo[@foo]`).
- With `[@ocamlformat "disable"]` on the item, the binding starts on its own
  line and `in` stays at the end of the item:
  ```ocaml
  let f () =
    let open [@ocamlformat "disable"] X in
    ()
  ```
  (0.28.1: `let f () = let open [@ocamlformat "disable"] X` / `  in`). When the
  disabled item spans several lines (e.g. a `struct ... end [@ocamlformat "disable"]`),
  `in` is put right after the attribute on its last line.

## `let module` layouts

- `janestreet` profile with `let-module=compact` set explicitly (the
  profile's own default is `sparse`): `in` now follows the compact layout of
  the other profiles. After a functor application to a `struct` that starts
  on the `let module` line, `in` goes at the end of its last line
  (`    end) in`, or `    [@foo] in` when an attribute follows), and when a
  comment between `module` and the name forces the binding to break, the
  binding ends with `  struct end in` (`struct` at the `let` column). A binding that breaks
  after `=` (e.g. a functor applied to several `struct`s, one per line) still
  has `in` on its own line. (0.28.1 put `in` on its own line in all of these.)
- `janestreet` profile with its default `let-module=sparse`: `in` stays on its
  own line after any multi-line `let module` binding, as in 0.28.1:
  ```ocaml
  let module M = struct
    type t = int
  end
  in
  ```
  (also `    end)` / `  in`, `    [@foo]` / `  in`, `  struct end` / `  in`, and
  after a long module path broken after `=`). The one change is that an
  application of a functor to a `struct` now starts on the `let module` line:
  `let module X = Map.Make (struct` (0.28.1 broke after `=`).
- Other profiles, `let-module=sparse`: when a comment between `module` and
  the name forces the binding to break, the module expression is indented
  and `in` goes on its own line:
  ```ocaml
  let module
    (* comment *)
    M =
    struct end
  in
  ()
  ```
  (0.28.1 printed `  struct end in`).

## `if` with a comment before `begin`

When a `then` branch is a `begin ... end` block preceded by a comment on the
`then` line, `begin` is now aligned with `if` (two spaces less than 0.28.1):
```ocaml
let () =
  if true then (* a *)
  begin
    ()
  end
```
This holds in every `if-then-else` style.

## Comments

- `M with module A := A (* test *)`: a comment after a `with` constraint stays
  at the end of that line (0.28.1 moved it to its own line), also in a chain
  `with module A := A (*test*)` / ` and module A = A (*test*)`.
  Exception: when a module type has several `with` groups
  (`S with ... and ... with ...`), a comment that follows the last constraint
  of a `with` group and comes before the next `with` keyword stays on its own
  line, as in 0.28.1. For example
  ```ocaml
  module type T =
    module type of X
      with module P := P (* c1 *)
       and module Q = Q
      with module R = R
      (* c2 *)
      with module U = U
  ```
  (`(* c1 *)` is followed by `and`, so it is joined; `(* c2 *)` is followed by
  `with`, so it keeps its own line).
- With `letop-punning=always`, comments around a punned binding move as in
  this example:
  ```ocaml
  (* input *)
  let r =
    let* (* 1 *) x (* 2 *) = (* 3 *) x (* 4 *)
    and* (* 5 *) y (* 6 *) in
    (x, y)
  (* letop-punning=always *)
  let r =
    let*
        (* 1 *)
        (* 3 *) x
    (* 2 *)
    (* 4 *)
    and* (* 5 *) y
      (* 6 *)
    in
    (x, y)
  ```
  With `letop-punning=never` (and `preserve`), the binding keeps
  `let* (* 1 *) x (* 2 *) = (* 3 *) x (* 4 *)` and `and* (* 5 *) y =` / `y`
  / `(* 6 *)` on separate lines.

## Documentation comments and `.mld` files (Odoc 3.0)

(These apply wherever doc comments are parsed: `.mld` files, and `.ml`/`.mli`
doc comments when `parse-docstrings` is on, as in the `default` profile.)

- Code blocks `{[ ... ]}` and `{@lang[ ... ]}` (with or without metadata,
  OCaml or not) and verbatim blocks `{v ... v}` take their content the way
  Odoc 3.0 does, relative to the column C of the opening `{`:
  1. If the rest of the opening line after `{[` / `{v` is blank, that line is
     dropped; otherwise the text on the opening line counts as if it started
     at column C (so `{@sh[ echo hi ]}` has the content line ` echo hi`, with
     one leading space). Blank lines at the end of the content (just before
     `]}` / `v}`) are not printed. Blank lines at the start, after the
     dropped opening line, are kept (see 4).
  2. C spaces of indentation are removed from every line, or fewer if a
     non-blank line has less leading whitespace (blank lines do not count).
  3. An OCaml block (no language, or `ocaml`) that parses is formatted from
     this de-indented text and printed at column C (0.28.1 indented it 2
     more); text that the formatter keeps as written, such as the
     continuation lines of a comment or the inside of a multi-line string,
     keeps its offset from the de-indented text. Any other block (another
     language, or OCaml that does not parse) and every verbatim block is
     printed line by line exactly as de-indented, each line starting at
     column C, trailing spaces removed. Example in a doc comment whose
     `{@sh[` is at column 4:
     ```
     (** {@sh[ cd src
            && make
              && make test ]} *)
     ```
     becomes `(** {@sh[` / `     cd src` / `       && make` /
     `         && make test` / `    ]} *)` (columns 5, 7, 9: by rule 1 the first line counts as
     column 4 plus its one space, i.e. 5, and the others are at 7 and 9;
     de-indentation removes 4 and printing adds 4 back). In a `.mld`
     file, at top level (C = 0), OCaml code therefore starts at column 0,
     while a non-OCaml or unparsable block keeps its source indentation.
  4. A code block always has `{[`, the content and `]}` on separate lines.
     A verbatim block whose content is a single line becomes `{v a v}`;
     otherwise `{v`, the lines and `v}` are on separate lines. In both, the
     first content line is printed after a line break indented to column C,
     so if that first line is empty it shows as C spaces; later empty lines
     are printed empty. Example: `(**{v` / (empty) / `  foo` / (empty) / `v}*)`
     (C = 3) becomes `(**{v` / `   ` (3 spaces) / `   foo` / `   v}*)`.
  Example of the indentation rule for verbatim: in a doc comment whose `{v`
  is at column 4, content lines indented by 3 and 2 in the source are printed
  indented by 5 and 4.
- Toplevel phrases (`# ...;;`, with `parse-toplevel-phrases`): a code block
  is read as toplevel phrases only if, after the de-indentation above, its
  first non-empty line starts with `#` at column 0 (a non-empty line that
  does not start with `#` is output, and output before the first phrase
  makes the block invalid). Valid toplevel blocks in `.ml`/`.mli` doc
  comments are still formatted as before, only moved to the new code-block
  column. Invalid ones are printed as described for unparsable blocks (3
  and 4). So a block whose phrases are indented more than its `{[` is kept
  as written: in a doc comment with `{[` at column 4, the content
  (empty) / `      # f 1;;` / (empty) / `      # g 2;;` (phrases at column
  6) is printed as `{[` / `    ` (4 spaces) / `      # f 1;;` / (empty) /
  `      # g 2;;` / `    ]}`, unformatted. In a `.mld` file the `{[` is at
  column 0, so a block written as `{[` / `  # let x = 1;;` / `]}` (phrases
  indented by 2) is kept exactly as written, indentation included, while a
  plain OCaml block next to it moves to column 0.
- `{@ocaml kind=toplevel env=e1[` keeps all its metadata on the opening line.
- New Odoc 3.0 tags are accepted and printed as written, one per line:
  `@toc_status open`, `@toc_status hidden`, `@order_category`,
  `@order_category foo`.
- Media references `{image!foo}`, `{{audio!foo}bar}`, `{{video:foo}bar}`, ...
  are printed as written.
