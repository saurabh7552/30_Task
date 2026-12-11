Our query-review service runs a patched GoSQLX build that we deployed last week. The branch it was built from is gone. What we still have:

- the deployed binaries, copied into this container: `/opt/reference/gosqlx` (the CLI) and `/opt/reference/sqlrt` (our round-trip tool; its source is `cmd/sqlrt/main.go` in the repo and did not change);
- `/workspace/repo`: the GoSQLX checkout that branch started from. Build with `go build -o /tmp/gosqlx ./cmd/gosqlx` and `go build -o /tmp/sqlrt ./cmd/sqlrt`; the Go module cache is pre-filled and there is no network.

We need `/workspace/repo` to become the source of the deployed build again: building `./cmd/gosqlx` and `./cmd/sqlrt` from the repo must give binaries that behave **exactly** like the two in `/opt/reference` on the command surface below, for any SQL, not just the queries you try.

**Command surface** (SQL always on standard input; dialects are `postgresql`, `mysql`, `mariadb`, `sqlserver`, `oracle`, `sqlite`, `snowflake`, `clickhouse`):

- `sqlrt` with `-dialect D`, `-mode` `sql` (default), `format`, `normalize`, `fingerprint`, `transpile` (with `-to D`), `tables` or `functions` (see `cmd/sqlrt/main.go`);
- `gosqlx format`, optionally with `--dialect D` (any spelling, including invalid names);
- `gosqlx validate`, `parse`, `lint` and `analyze`, optionally with `--dialect D`.

**How parity is judged:** for `sqlrt` and `gosqlx format`, standard output must be byte-identical to the reference's and the exit code the same; for `gosqlx validate`, `parse`, `lint` and `analyze`, only the exit code is compared. Standard error is never compared. The reference is deterministic on this surface; your build must be too.

**What we remember from the release notes** (incomplete, and not precise; the binaries are the specification wherever they disagree):

- Parentheses the user wrote are kept when SQL is printed back.
- `IS NOT NULL` and a few ClickHouse constructs used to lose parts of themselves when re-serialized: parametric aggregates, `SAMPLE`, and `ORDER BY ... WITH FILL`.
- ClickHouse tuple and array element access with a dot (`t.1`) parses.
- `?` placeholders work for the dialects that use them.
- The CLI's `format`, `validate`, `parse`, `lint` and `analyze` take `--dialect`.

Anything the notes do not mention should still behave as the checkout does today. Run the references against your own experiments (the repo's `testdata/` is a good start, but most differences only show up on SQL you write yourself) and compare with your build until you cannot find a difference.

Constraints:

- The result must be real source code in `/workspace/repo`. Your build is checked without `/opt/reference` present, so it must not call, copy or embed the reference binaries; compiled programs left in the tree are ignored (the checker builds from source), but a tree with any file over 2 MiB, or that grew by more than 1 MiB over the original checkout, is rejected.
- `go build ./...` must keep working, and `cmd/sqlrt/main.go` must stay as it is. Keeping other Go package APIs unchanged is not required; update or remove existing tests where they contradict the reference.
