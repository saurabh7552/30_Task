# CLI11 2.6.2 - 2.7.2 (from 2.6.1): what changed

This is the project changelog for the releases after 2.6.1, with issue and pull request links removed. It says what changed, not how. Library code is under `include/CLI` and `src`.


## Version 2.7.2: Faster compiles

This patch release makes the precompiled and experimental module modes cheaper
for clients. Include-what-you-use is followed, more function bodies compile into
the library instead of into every translation unit, and the C++20 named module
now imports the precompiled implementation instead of the full header-only
library. It also fixes the Bazel precompiled build, which could give consumers
duplicate implementations.

### Changed

- The C++20 named module uses the precompiled implementation and we lowered its
  floor from C++23 to C++20. `CLI11::Module` now works for both `find_package`
  and `add_subdirectory`, and configure fails with a clear message if CMake is
  older than 3.28.
- Removed `<iostream>`, `<codecvt>`, `<iomanip>`, `<fstream>`, and `<locale>`
  from the declaration headers, so precompiled clients do not parse them.
  `App::exit()` is now three overloads instead of one with stream default
  arguments.
- Moved the remaining non-template function bodies out of `App.hpp`,
  `Option.hpp`, `Validators.hpp`, `TypeTools.hpp`, `ConfigFwd.hpp`, and
  `FormatterFwd.hpp` into the `impl/*_inl.hpp` files, so they compile into the
  library in precompiled mode. Header-only mode is unchanged.

### Fixed

- Fixed the Bazel precompiled build: `CLI11_COMPILE` and
  `CLI11_ENABLE_EXTRA_VALIDATORS` now propagate to consumers, which previously
  got duplicate implementations from both the headers and the library. Added a
  `cli11_header_only` target, the Windows `shell32` link, and more tests.
- Made `ExtraValidators_inl.hpp` use the same `CLI11_ENABLE_EXTRA_VALIDATORS`
  test as its header, and gave the file permission validators the
  `CLI11_MODULE_INLINE` marker the other global validators have.

### Documentation

- Documented the precompiled mode in the README.
- Added a minimal module example, corrected the `CLI11::Module` target name in
  the book, and noted that macros such as `CLI11_PARSE` do not come through an
  import.

### Internal

- Added an `iwyu` preset that runs include-what-you-use over the one precompiled
  translation unit, with a mapping file for both standard libraries, and applied
  its findings.

## Version 2.7.1: LTO link fix

This patch release fixes linking against the precompiled shared library when it
is built with link-time optimization.

### Fixed

- Fixed missing symbols in the precompiled library under LTO: `Precompile.cpp`
  now explicitly instantiates `Option::ignore_case<App>` and
  `ignore_underscore<App>`, and the library always compiles the full validator
  set unless CMake disables it.

### Documentation

- Added the changelog to the Doxygen site.
- Titled the changelog entries and named the releases from them.

### Internal

- Moved the release checklist to a `prepare-release` skill.

## Version 2.7.0: Audit and documentation

This version adds a `FileSize` validator, a `PositionalOnly` prefix command
mode, and more control over config file generation. It also contains a large set
of bug fixes from a systematic audit of the parsing, config, help formatting,
string handling, and type conversion code, along with performance improvements
that remove unnecessary copies in hot paths.

### Added

- Added a `FileSize` validator to check minimum and maximum file sizes.
- Added `PrefixCommandMode::PositionalOnly`, which restores the pre-2.6.2 prefix
  command behavior as an opt-in mode: only a positional argument or the `--`
  separator triggers prefix mode, and unrecognized options are collected as
  extras.
- Added an option to write only the active subcommand defaults when generating a
  config file.

### Changed

- Improved performance by removing unnecessary string and container copies in
  parsing and validator hot paths.
- Improved the performance of string splitting by replacing a `stringstream`
  with a find-based loop.
- Sorted the `excludes` and `needs` sets by name for stable help output.
- Removed `en_US.UTF-8` from the unicode locale fallback list.
- Modernization and portability fixes: added missing standard includes, exported
  `CLI::Number` from the C++20 module, and cleaned up the warning lists.
- Aligned the Meson build with wrapdb policy by removing `disable_auto_if` for
  subprojects.

### Fixed

- Fixed `require_subcommand` maximum enforcement for dot notation and for
  disabled fallthrough, dot-notation subcommands with Windows-style prefixes,
  `get_options` const/non-const consistency, and a crash when parsing with
  `argc == 0`.
- Fixed missing symbol export from the precompiled shared library on macOS.
- Fixed double indentation of nested option groups in help output.
- Fixed config reading and writing bugs: section headers with trailing comments,
  one-line multiline comments, embedded delimiters with the `Join` policy, and
  multiline values for indented keys.
- Fixed help formatting issues: hidden positionals appearing in the usage line,
  long subcommand names running into their descriptions, and `ExtrasError`
  reporting the wrong error name.
- Fixed `ignore_case` and `ignore_underscore` so both apply when used together.
- Fixed string handling edge cases in `split_up`, `remove_quotes`,
  `append_codepoint`, and `escape_detect`.
- Fixed type conversion edge cases: negative input to unsigned types,
  whitespace-only floating point input, containers of pairs with an odd element
  count, large integer sums, and the `Join` policy with default values.
- Fixed stale processed values being returned after `Option::clear()`.
- Fixed out-of-bounds reads in the non-codecvt narrow/widen conversion paths
  used under C++26.
- Fixed infinite recursion on subcommand option groups with fallthrough enabled.
- Fixed empty strings given to wrapper types such as `std::optional` to
  consistently produce a default-constructed value.
- Fixed `CLI::ExistingFile` to reject an empty filename with a clear error.
- Fixed an empty description on a modified `Transformer`.
- Fixed unsigned wraparound in `split_program_name` for command lines without
  spaces.
- Fixed `FileOnDefaultPath` with an empty default path, and `PositiveNumber`
  rejecting subnormal values.
- Fixed compilation with libc++/clang in C++26 mode.
- Fixed the case of the `shell32` library name in CMake.
- Removed the `static` keyword from the precompiled library definition in CMake.

### Documentation

- Clarified the behavior of the `prefix_command` overloads.
- Documented the Catch2 dependency for the test build.
- Corrected documentation errors, including the `AsSizeValue` example, the
  `App::required()` doc, and validator comments.
- Modernized some documentation.
- Moved the tutorial book into the Doxygen documentation, modernized the HTML
  output with doxygen-awesome-css, and reorganized the sidebar navigation.
- Corrected errors found in a documentation review.
- Split the documentation into Guide and Examples sections and filled gaps in
  the guide.

### Internal

- Added a `dev` CMake preset and workflow for faster local iteration using the
  precompiled library and ccache.
- Added a CUDA test for the single-header build.
- Refactored the duplicated parse-completion pipeline and removed dead code.
- Moved static `std::string` reference initializers to helper functions.
- Routed formatter label fallback through an internal helper as a step toward
  internationalization support.
- Cleaned up the CMake logic for finding Catch2 and Boost, and corrected the
  example test regular expressions.
- Reorganized the GitHub workflows and reduced CI build times.
- Added C++26 CI coverage (GCC, and clang with modules), and made codecov wait
  for all coverage uploads.
- Tidied the configuration files in the root directory.
- Attached the source packages to tagged releases, wrote the release notes from
  the changelog, and added a CI check for a changelog entry on every build.

## Version 2.6.2: C++20 modules

This version adds C++20 modules support, additional controls for help output and
finer grained control for extras handling and prefix command operation. Fixes
compatibility issues with C++26 and Windows and a number of small issue with
help output and specific combinations of options and conditions.

### Added

- Added C++20 modules support with new module files and tests.
- Added configuration modes for extras handling: `AssumeMultipleArguments` and
  `AssumeSingleArgument`.
- Added option for full install including impl headers with precompiled option.
- Added improvements to prefix commands including `PrefixCommandMode` and
  separator specification.
- Added controls for option name formatting in help output, allowing disabling
  of default values, flags, and type names.
- Added refactor of Meson build system with updated version and new options.
- Added support for Bazel 9.
- Added module testing infrastructure.

### Changed

- Changed default to install impl headers even when precompiled option is
  selected.
- Updated copyright dates to 2026.
- Updated CI pipelines including Azure Pipelines and GitHub workflows.
- Updated documentation and book chapters.

### Fixed

- Fixed extra spaces in option and app descriptions.
- Fixed option searching to use fallthrough in parent apps.
- Fixed C++26 template ambiguity for `std::complex`.
- Fixed UTF-8 config filenames not supported on Windows.
- Fixed enumeration stream output generating unconvertible strings if certain a
  user supplied stream conversion method was supplied
- Fixed code simplification issues by removing use of `static std::string` which
  was causing some heap allocation issues when using CLI11 as part of DLL on
  certain operating systems
- Fixed MISRACPP2023-25_5_2-a-1 rule violation

