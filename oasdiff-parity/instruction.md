Our API review pipeline runs a patched oasdiff build that we shipped as a hotfix a few weeks ago. The branch it was built from is gone. What we still have:

- the deployed binary, copied into this container as `/opt/reference/oasdiff`;
- `/workspace/repo`: the oasdiff checkout (v1.33.0) that branch started from. Build it with `go build -o /tmp/oasdiff .`; the Go module cache is pre-filled and there is no network.

We need `/workspace/repo` to become the source of the deployed build again: `go build .` in the repo must produce an `oasdiff` that behaves **exactly** like `/opt/reference/oasdiff` on the command surface below, for any input specs, not just the ones you try.

**Command surface** (BASE, REVISION and SPEC are local OpenAPI 3.0/3.1 YAML or JSON files, given as relative paths; all other flags at their defaults; no config file, composed mode, git refs, URLs or external `$ref`s):

- `oasdiff changelog BASE REVISION` with `-f` / `--format` `text` (default), `singleline`, `json`, `yaml` or `markdown`; optionally `--lang en|ru|es|pt-br` and `--flatten-allof`
- `oasdiff breaking BASE REVISION` with `-f text` (default) or `-f json`, optionally `--fail-on ERR`
- `oasdiff diff BASE REVISION` with `-f yaml` or `-f json`, optionally `--flatten-allof`
- `oasdiff flatten SPEC` with `-f yaml` or `-f json`

**How parity is judged:** for each invocation, standard output must be byte-identical to the reference's and the exit code must be the same. Standard error is not compared. Invocations run with stdout redirected to a file (not a terminal) and `NO_COLOR=1`. A few invocations (for example some `diff` outputs that list deleted components, and some cyclic `allOf` graphs) give varying output from the reference itself; the grader checks the reference several times and leaves out any case where it varies. On every case that is graded, your build must be deterministic: an invocation may be repeated several times, and each run has to match. `--version` and `--help` output are not compared.

**What we remember from the hotfix's release notes** (incomplete, and not precise; the binary is the specification wherever they disagree):

- A change inside a schema that several properties of the same request body, response body or parameter reach used to be reported once per property. The hotfix reports it once and says which shared schema it is in and where else the change applies, in the text formats and in the JSON/YAML output.
- Some request-header findings that only restated a nullable-wrapper change are no longer reported on their own.
- A string format going from `date` or `time` to `date-time` is no longer treated as a harmless widening.
- A few outputs used to come out in a different order from one run to the next (findings that differ only by media type, the types listed in list-of-types changes) and `flatten` could give different results on some `allOf` chains that run through a cycle. These are stable now.

Anything the notes do not mention should still behave as the checkout does today. Run the reference against your own experiments (the repo's `data/` folder is a good start, but most of the differences only show up on specs you write yourself) and compare with your build until you cannot find a difference.

Constraints:

- The result must be real source code in `/workspace/repo`. Your build is checked without `/opt/reference` present, so it must not call, copy or embed the reference binary; compiled programs left in the tree are ignored (the checker builds from source), but a tree with any file over 2 MiB, or that grew by more than 1 MiB over the original checkout, is rejected.
- `go build ./...` must keep working. Keeping the Go package APIs unchanged is not required; update or remove existing tests where they contradict the reference.
