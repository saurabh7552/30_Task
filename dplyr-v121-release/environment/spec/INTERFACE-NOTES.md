# Names the checking code uses

- `df_n_col(x)` (internal, not exported; defined in the package namespace) returns the number of columns of a data frame `x`: the length of the unclassed list. It errors for something that is not a list. Our test code calls it where it would otherwise call `ncol()`. `mat_n_col(x)` is its counterpart for matrices and is just `base::ncol(x)`.
- New exported functions are `filter_out()`, `when_any()`, `when_all()`, `replace_when()`, `recode_values()` and `replace_values()`; they must be listed in `NAMESPACE`.
- `filter_out()` drops exactly the rows that `filter()` with the same conditions would keep, a missing condition value
  counting as `FALSE` (so that row is kept): `filter()` and `filter_out()` with the same conditions together give back
  every row. This also holds with no conditions: `filter(df)` keeps every row, so `filter_out(df)` and
  `filter_out(df, !!!list())` return zero rows (`df[0, ]`).

## Signatures and rules of the new functions

Arguments after `...` in these functions have no leading dot, because `...` must be unnamed in all of them: a named
argument in `...` (e.g. `when_any(x = TRUE)`, `replace_when(1, foo = TRUE ~ 2)`, `recode_values(1, foo = 1 ~ 2)`) is
an error. This is stricter than `case_when()`, which still accepts names.

- `when_any(..., na_rm = FALSE, size = NULL)` and `when_all(..., na_rm = FALSE, size = NULL)`
  - Inputs must be plain logical vectors: no casting (`1` is an error), no arrays (also not 1-D), no classed logicals;
    extra attributes are fine. The result is always a new bare logical vector: unlike `x | y`, attributes of the
    inputs are never carried over, not even when there is only one input. Inputs are not recycled: all must have the
    same size, and that size must equal `size` when `size` is given (`when_any(TRUE, c(TRUE, FALSE))` and `when_any(TRUE, size = 2)` are errors).
  - `NA` follows `|` / `&` when `na_rm = FALSE`. With `na_rm = TRUE` a missing value counts as `FALSE` for
    `when_any()` and as `TRUE` for `when_all()` (so `when_all(NA, NA, na_rm = TRUE)` is `TRUE`).
  - With no inputs the result has size `size`, or 0 when `size` is `NULL`: `when_any()` is `logical()`,
    `when_any(size = 1)` is `FALSE`, `when_all(size = 1)` is `TRUE`.
  - `na_rm` must be a single `TRUE`/`FALSE` and `size` a whole number, otherwise an error.
- `replace_when(x, ...)`: `...` holds `condition ~ value` formulas (`NULL` inputs are dropped). Each condition must
  have exactly the size of `x`; unlike `case_when()` a condition is not recycled (`replace_when(c(1, 2, 3), TRUE ~ 0)`
  is an error). Values may be size 1 or the size of `x`. The result keeps the type and the names of `x`. With no
  conditions it returns `x` unchanged.
- `recode_values(x, ..., from = NULL, to = NULL, default = NULL, unmatched = "default", ptype = NULL)` and
  `replace_values(x, ..., from = NULL, to = NULL)`
  - Give either formulas `old ~ new` in `...` or a lookup table in `from` and `to`, not both. `from` without `to` (or
    the reverse) is an error, and so is `recode_values()` with neither; `replace_values(x)` with neither returns `x`.
    Every element of `...` must be a two-sided formula.
  - When `from` and/or `to` is a list, each element is one entry of the table, exactly like one formula
    `from[[i]] ~ to[[i]]`: an element of `from` lists several old values, and an element of `to` is a replacement of
    size 1 or of the size of `x` (taken at the matching positions). `to` must recycle to the size of the `from` list.
    `recode_values(1:4, from = list(c(1L, 3L), 4L), to = list(0L, 5L))` is `c(0L, NA, 0L, 5L)`. (Use
    `vctrs::vec_recode_values()` to treat lists as plain vectors.)
  - `NA` and `NaN` are matched exactly, and a missing value is unmatched unless the table handles it.
  - `recode_values()`: unmatched values get `default` (size 1 or the size of `x`, `NA` when `NULL`), or an error with
    `unmatched = "error"`. The result type is the common type of the new values and `default`, or `ptype` when given
    (values that cannot be cast to it are an error). Names come from the new values and `default`, not from `x`.
  - `replace_values()`: the result keeps the type of `x` (new values are cast to it, e.g. to a factor's levels; an
    impossible cast is an error) and the names of `x`.
- `case_when()` (and the new functions) no longer accept classed logical conditions such as
  `structure(c(FALSE, TRUE), class = "my_logical")`: that is an error now.
- `expand_if_across(quo)` (internal, used by `filter()` for `if_any()`/`if_all()`) now returns one quosure instead of a
  list, and the expression it builds reaches the dplyr helpers it calls through the dplyr namespace
  (`asNamespace("dplyr")`), so the expansion works wherever it is evaluated.
