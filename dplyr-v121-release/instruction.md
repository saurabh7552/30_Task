`/workspace/repo` is the dplyr data manipulation package at 1.1.4. We need release 1.2.1. `/workspace/spec/RELEASE-NOTES.md` is the NEWS for 1.2.0 and 1.2.1 and `/workspace/spec/INTERFACE-NOTES.md` lists a few names our test code uses (read both; together they are all the specification there is); the repository's own `NEWS.md`, manual pages and vignettes describe 1.1.4.

The notes say what changed, not how. Where they are silent, behave the way the rest of dplyr does: its conventions for argument names and defaults, tidyselect and `.by` handling, vctrs type and size rules (`vctrs::vec_ptype2()`, `vec_cast()`, recycling), lifecycle deprecation messages, and error classes apply to the new code. The package exports are listed in `NAMESPACE`; the new functions must be exported there (it is not regenerated for you; edit it directly).

Notes:

- Run the tests with `Rscript -e 'pkgload::load_all("."); testthat::test_dir("tests/testthat", package = "dplyr", load_package = "none")'` from the repository root. R, the toolchain and every dependency are installed (`NOT_CRAN=true` is set so no test is skipped) and there is no network. The installed `dplyr` in the library is 1.1.4 and is only there for the other packages that import it; your tree is loaded from source.
- Update or remove existing tests that contradict the new behaviour. We replace `tests/` with our own copy when we check your work, so tests you add are for your own use. Snapshot files (`tests/testthat/_snaps/`) are not used, so error message wording is not compared; error classes and conditions are. A package that does not compile or load scores 0. One test is one `test_that()` block.
- Keep `/workspace/repo` a plain source tree: no compiled programs (`src/*.o` and `src/*.so` are rebuilt), nothing over 1 MiB.
- Behaviour the notes do not mention must keep working; we check the whole existing suite as well as the new behaviour.
