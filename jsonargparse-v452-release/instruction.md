`/workspace/repo` is jsonargparse at v4.51.0. We need the 4.52.0 release: `/workspace/spec/RELEASE-NOTES.md` is its changelog section, and `/workspace/spec/BEHAVIOUR-NOTES.md` gives the details it leaves out (the import path policy with its default deny list, and the exact messages and logs we check); together they are all the specification there is. The repository's own documentation (`DOCUMENTATION.rst`, `sphinx/`) still describes 4.51.

The notes say what changed, not how. Where they are silent, behave the way the rest of the library does: its conventions for error messages, help output, logging, deprecations and parsing settings apply to the new code. A few names that our test code imports from private modules are listed in `/workspace/spec/INTERFACE-NOTES.md`; use exactly those names.

The new JSON Schema completion type (`--print_completion=jsonschema`, `get_completion_script("jsonschema")`) is experimental and its details are not part of what we will check; implement it as far as you find sensible after the rest.

Notes:

- Run the existing tests with `python -m pytest jsonargparse_tests -q` from the repository root. `jsonargparse` is imported from the working directory; do not install it. All dependencies the test suite needs are installed and there is no network.
- Update or remove existing tests that contradict the new behaviour. We will replace the `jsonargparse_tests` directory with our own copy when we check your work, so tests you add are for your own use.
- We test only your `jsonargparse/` package (with the original `pyproject.toml` and our test directory); other files in the repository are not used by our checks.
- Keep `/workspace/repo` a plain source tree: no compiled programs, nothing over 1 MiB, nothing that grows the tree by more than 2 MiB.
- The existing behaviour that the release notes do not mention must keep working; we check the whole existing test suite as well as the new behaviour.
