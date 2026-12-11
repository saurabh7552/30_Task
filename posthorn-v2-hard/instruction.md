We run Posthorn, an outbound mail gateway written in Go. `/workspace/repo` is the v1.0.0 checkout (the Go module is in `core/`; build it with `cd core && go build -o /tmp/posthorn ./cmd/posthorn`). The Go module cache is pre-filled, including the pure-Go SQLite driver `modernc.org/sqlite v1.59.0`, and there is no network. Add what you need to `core/go.mod` and `core/go.sum` (for example with `go mod tidy`); do not vendor dependencies.

We want everything that shipped in releases 1.1.0, 1.2.0 and 2.0.0. What we have:

- `/workspace/spec/RELEASE-NOTES.md`: the release notes of those three versions. They say what changed; they do not say how.
- `/workspace/spec/INTERFACE-SHEET.md`: the config keys and wire formats the new features must use, so that your build talks to our existing apps and providers.
- v1.0.0's own documentation under `/workspace/repo/site/` and the design notes in `/workspace/repo/spec/`.

Everything new is opt-in or backwards-compatible: a v1.0.0 config must behave exactly as before, and the existing conventions of the codebase (error classification, retry policy, response shapes, config strictness, logging) apply to the new code unless the notes say otherwise.

Where the notes and the sheet are silent, do what a careful maintainer of this codebase would do. We will start the binary you build against stand-in providers and receivers and exercise it end to end, feature by feature, over its config, HTTP, SMTP and command line.

Constraints:

- The result must be real Go source in `/workspace/repo`. Compiled programs are ignored; a tree that grew by more than 2 MiB over the checkout or carries a file over 1 MiB is rejected.
- `cd core && go build ./... && go vet ./...` must keep working. Update or remove existing unit tests where they contradict the new behaviour; adding your own is welcome.
