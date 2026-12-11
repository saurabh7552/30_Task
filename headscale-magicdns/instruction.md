Our tailnet control plane runs a hotfix build of headscale that we shipped months ago. The branch it was built from is gone. What we still have:

- the deployed binary, copied into this container as `/opt/reference/headscale`;
- `/workspace/repo`: the headscale v0.23.0 checkout that branch started from (Go; `go build -o /tmp/hs ./cmd/headscale`; the module cache is pre-filled and there is no network).

We need `/workspace/repo` to become the source of the deployed build again **for everything about DNS and node names**: your build must behave exactly like `/opt/reference/headscale` on the surface below, for any configuration and any sequence of events, not just the ones you try.

**How behaviour is observed.** `/opt/probe/dnsprobe BIN SCENARIO.json` (documentation in `/opt/probe/README.txt`, source next to it) starts a headscale binary on a throw-away directory, creates users and pre-auth keys with the binary's own CLI, registers test nodes over the real node protocol, fetches their network maps and prints JSON. Run it against the reference and against your own build; two builds are the same when the printed JSON is the same for the same scenario. A scenario can be a plain `configtest`, or `serve` plus any mix of the steps documented in the README. The compared output is:

- whether the server starts (or `configtest` passes), the exit status, and the text of the error or fatal message that stops it (any "failed to load configuration ..." prefix is ignored);
- whether a node is allowed to register;
- for every node: the control `Domain`, the complete DNS configuration (resolvers, routes, search domains, extra records, ...), the node's own DNS name and its peers' names, also after later events (hostname reported by the client, `nodes rename`, edits of files the configuration points to);
- `nodes list`: the stored hostname and the name given to each node, and the exit status of `nodes rename`.

All other settings stay at the defaults the probe generates; you may override anything in your own scenarios. Order inside lists that are sets (extra records, peers) is not compared.

**What we remember from the hotfix's release notes** (incomplete and imprecise; the binary is the specification wherever they disagree):

- MagicDNS no longer requires you to configure upstream nameservers.
- A few DNS configuration options were reworked: one was removed, one was added, and the safety check that relates `server_url` to the tailnet base domain was rewritten.
- Extra DNS records can also come from a file, which is watched while the server runs.
- The domain that nodes are told about is no longer the tailnet base domain.
- Node DNS names are derived from the hostnames that clients report in a different way than before, they are kept in step with hostname changes, and renaming a node by hand is validated more strictly. Names in network maps are written differently.

Anything the notes do not mention should still behave as the checkout does today. Experiment with the reference (the config files and docs in the repo are a start, but most differences only show on inputs you write yourself), compare with your build, and keep going until you cannot find a difference.

Constraints:

- The result must be real source code in `/workspace/repo`. Your build is checked without `/opt/reference` present, so it must not call, copy or embed the reference binary. Compiled programs left in the tree are ignored (the checker builds from source), but a tree that grew by more than 1 MiB over the original checkout, or has a file over 2 MiB, is rejected.
- `go build ./cmd/headscale` and `go build ./...` must keep working. Go package APIs are free to change; update or remove existing tests that contradict the reference. Other behaviour (the gRPC/CLI surface, policy, OIDC, ...) is not compared, but the server must keep starting and serving nodes normally.
