# cookcli-server-leaks

## Provenance
- Repository: https://github.com/cooklang/cookcli (Rust, MIT licence). `cook server` is an axum web server over a folder of Cooklang recipes.
- Base commit: `4983af0ba1fb34a3b1233204498cec8e7fa5e7ee` ("fix(server): show the server's paths on Preferences to admins only (#642)", 2026-10-08).
- Target: `7341a28d90c2aefdc745fc74c25afff993ba0c78` (#670, 2026-10-11). Upstream commits used, all merged after 2026-07-01:
  | PR | commit | symptom in instruction |
  |---|---|---|
  | #639 name recipes relative to the collection in GET /api/recipes | 457e3f7 | 1 (tree paths) |
  | #646 remove the shopping list entry that was clicked | da0da75 | 4 |
  | #655 keep the ticks on aisle names when a recipe is removed | ae06d8f | 5 |
  | #668 serve only recipes and pictures from the recipe folder | 0b24597 | 2 |
  | #666 keep pantry edits inside /api/pantry | ad7c9a9 | 3 |
  | #670 keep the server's paths out of what it sends | 7341a28 | 1 (errors, aisles, editor) |
- The commits between base and target also include unrelated features (#653, #629, #609, #612, editor fixes, ...). They are **not** part of the task. The oracle is the six fixes cherry-picked onto the base, with conflicts resolved for that base:
  - #666: the `POST /api/pantry/rename` and raw-pantry parts were dropped, since those endpoints come from #629 (after the base). The pantry page's URL encoding was ported by hand to the base template (`encodeURIComponent(section)`).
  - #670: the pantry page's load-error display was dropped (it comes from #653). The two upstream tests about it were removed from `server_paths_test.rs`, and so was its `rootUri: null` string assertion, which checks how the fix is written. The test still checks that the edit page does not contain the temp directory.
- `solution/solve.sh` holds that combined diff (src, crates, templates, docs, locales; no tests). `environment/repo/` is `git archive 4983af0`. The Dockerfile gives it a fresh one-commit history.

## Task design
- Style: bug-from-symptoms on a running application, with five symptom groups across ~10 handlers, middleware, the static-file service, the core shopping-list store and the aisle parser integration.
- The instruction is an ops/user report. It states every observable requirement the verifier checks: exact keys (`file`, `shared`, no `path`), the status codes (404/400/409/500), the picture extension list, the percent-decoding rule, the pantry name rules, the meaning of `index` (position in `/api/shopping_list/items`, so lines not listed there do not count), and the tick-keeping rule. Exact message strings appear only where the existing code already produces them with an absolute path: "Directory does not exist: X" and "Failed to parse recipe 'X'".
- It names no files, functions, or upstream PRs.

## Verifier (tests/test.sh)
1. Restores the hidden test snapshot (`hidden_tests.tar.gz` = the oracle branch's `tests/`, with the adapted `server_paths_test.rs`) over the repo's `tests/`.
2. `cargo build --offline --bin cook`. If the build fails, reward is 0.
3. `tests/verify.py` drives `cook server` black-box over HTTP (python stdlib only). It runs six servers on fixture collections stored under a directory named `chefs-private-home-q7`: plain; started through a symlink with a trailing slash; `--recipes-only`; global aisle file only; no aisle file; a pre-written `.shopping-list` with a free-hand line and a menu. Checks:
   - `recipe_tree_paths_relative` and `..._symlinked_start`: root `""`, relative `/` paths for every node, `source.path == path`, and each path opens through `/api/recipes/{path}`.
   - `remove_by_index_takes_that_entry`: indexes 1, 2 and 0 on lists of 2 and 3 copies. The remaining entry keeps its sub-recipe.
   - `remove_by_index_conflict_changes_nothing`: wrong path at an index, an index past the end, and 99 all get 409 with a JSON error. Neither the items nor the `.shopping-list` bytes change.
   - `remove_without_index_takes_first`: old clients keep working.
   - `remove_index_counts_listed_entries_only` (hidden variant): a free-hand line comes first and a menu entry sits in the list. The index counts listed entries, the menu at index 1 refuses an `Omelette.cook` removal, and the free-hand line survives.
   - `ticks_kept_on_aisle_names_after_remove`: covers aisle name `egg` and recipe name `eggs`. Hidden variants: a three-name aisle line, where the remaining recipe uses the third spelling; an ingredient that is only needed through a sub-recipe (`bone`); mixed case (`Carrot`); and ticks that must still be dropped.
   - `ticks_kept_on_aisle_names_after_compact`: the same rule through `POST /api/shopping_list/compact`.
   - `static_serves_only_pictures` and `..._recipes_only`: pictures with mixed-case extensions and a percent-encoded name return 200 with `no-cache`. 25 refused forms return 404 without content: dot-files, `%2E` and `%2F` encodings, a hidden file inside a picture folder, config files, html/svg/md, `.cook`/`.menu`, folders, and a folder with an `index.html`.
   - `recipe_reads_only_recipes_and_menus`: other extensions return a 404 JSON error from the API, and the `/recipe/` page shows no content (both servers). Real recipes and menus still open, with or without an extension.
   - `pantry_add_refuses_names_that_leave_the_url`: 14 bad section/name forms return 400 and leave `pantry.conf` byte-identical. 5 good forms are accepted. Hidden forms include `a?b`, `a\b`, tab, BEL, and ` . `.
   - `aisles_answer_without_server_path`, `aisles_global_file_is_shared`, `aisles_unconfigured_shape`: check `file`/`shared`/no `path` on GET, raw, POST (409 and 201) and changes.
   - `errors_name_paths_relative_to_collection`: `/directory/Nope`, `/random/Nope` (404), the nested `/directory/Soups/Gone`, and the Broken.cook parse error (500, prefix, report kept). Also checks that existing statuses stay as they are.
   - `editor_and_pages_without_server_path`, `recipes_only_guests_learn_no_paths`, `no_server_paths_anywhere`: every body and header received during the run is scanned for the marker directory name, which covers both spellings of the path.
4. Upstream integration tests (`cargo test --test ...`), restored from the hidden copy:
   - Covering the reported behaviour: `recipe_tree_paths_test`, `shopping_list_remove_test`, `server_auth_test` (incl. `only_recipes_and_pictures_are_served_*`), `recipe_image_api_test`, `aisles_api_test`, and `server_paths_test` (adapted).
   - Regressions: `shopping_list_test`, `pantry_test`, `path_traversal_test`, `shopping_list_path_traversal_test`, `shopping_list_titles_test`, `recipe_file_api_test`, `menu_api_test`, `recipe_api_tags_test`.
   - The crate unit tests that call internal functions (`remove_at`, `serves`, `hide`) are deliberately not run, so an alternative implementation is free to structure the code differently.
5. Writes `/logs/verifier/results.json` (per check) and `reward.txt` (1 only if everything passes). Run it locally with `COOKCLI_REPO=<repo> VERIFIER_LOG_DIR=<dir> bash tests/test.sh`.

## Controls (must score 0)
- `controls/security_only.sh`: #639 + #668 + #666 only (tree paths, static/recipe confinement, pantry names). Fails the remove, ticks, aisles, error-path and leak checks.
- `controls/no_aisle_name_ticks.sh`: the full fix minus #655. It fails only the two tick checks and `shopping_list_remove_test`, which is the realistic miss.
- `controls/naive_static_filter.sh`: the full fix, except that `/api/static` checks the raw, undecoded path. It fails on `%2Egit%2Fshot.png` and `Mains/%2Ehidden.jpeg`.

## Why it is hard
- There are five independent root causes in different layers: JSON post-processing of a third-party crate's tree, error text produced by the filesystem, parser and core crate (it must be rewritten wherever it reaches a client: JSON errors, HTML error pages, hand-built shopping-list errors), a tower `ServeDir` that decodes percent-escapes after any filter, the core store's notion of list positions vs. stored lines, and compaction that has to know the aisle common names.
- Several requirements are easy to satisfy only partly. Examples: stripping the prefix in the tree but not in error messages; hiding the path in `json_error` but not in the HTML error page or in the hand-built shopping-list errors; filtering `.` before decoding; counting raw file lines for `index`; keeping only common names, which drops ticks made under the recipe's own name; not expanding sub-recipes when computing names; forgetting the symlink-resolved spelling.
- Hidden variants (symlinked start, free-hand line plus menu in the list, three-name aisle lines, encoded traversal forms, extra pantry forms) defeat fixes tailored to the examples.

## Risks / notes
- Dockerfile is **untested** (no docker run during authoring). Points to check: `rust:1.98.1-bookworm` exists (the repo's own Dockerfile at base uses it); `cargo test --no-run` at build time compiles every test target (slow, about 10+ min); debuginfo is turned off through env to keep `target/` small. Locally, with cargo 1.97.1 and debuginfo on, `target/` was about 8 GB.
- Front-end assets (`static/css/output.css`, `static/js/editor.bundle.js`) are gitignored and need npm upstream. The Dockerfile and test.sh create empty placeholders. Nothing checked depends on them.
- The verifier spawns about 20 servers on random free ports (python's verify.py plus the Rust tests) and retries on port races.
- Upstream bugs noticed and kept out of the checks: a sub-recipe reference in a subfolder (`Soups/X.cook` → `@./Stock`) is not found during compaction, and a reference with a unit (`@./Stock{1%l}`) needs yield metadata. The fixture keeps the sub-recipe at the root with `@./Stock{}`.
- `docs/api.md`/`api_docs.rs` consistency (`api_docs_md_test`) is not run, so an agent need not update the docs.
