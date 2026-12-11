# headscale-magicdns: authoring notes

Style: **behaviour parity with a later release** (Go), observed black-box through a protocol-level probe. The agent gets the
v0.23.0 source (`/workspace/repo`), an offline Go module cache, a stripped reference `headscale` binary built from v0.26.1
(`/opt/reference/headscale`) and `/opt/probe/dnsprobe` (a small client that starts any headscale binary on a throw-away
directory, registers test nodes over the real Noise/ts2021 protocol and prints the DNS-related part of what the server says).
It has to find the behaviour changes by experimenting and make the source behave the same way. The requirement ("the probe
prints the same JSON for every scenario") is stated in full; the release-note bullets in the instruction are deliberately loose.

## Provenance and guidance

- Repository: https://github.com/juanfont/headscale (BSD-3-Clause), Go.
- Base (agent source): `10a72e8d` = v0.23.0 (2024-09-18), which is the base commit of the external benchmark sample `5ade486d` (headscale #1681
  "MagicDNS no longer requires nameservers", a *milestone bundle* of 82 issues/PRs spanning v0.23.0..v0.24.0, 802 source hunks;
  models score ~0.11 on it). `environment/repo` is `git archive` of it with `integration/` and `.github/` removed (Docker-based
  integration tests / CI); the image re-inits git with one commit.
- Target (reference binary): `474ea236` = v0.26.1 (2025-06-06), "just after" the external benchmark's range. `environment/reference.patch` =
  `git diff --binary v0.23.0 v0.26.1` restricted to non-test, non-documentation files (100 files, +10.7k/-10.9k lines, 1.1 MB);
  the Dockerfile applies it in a separate stage, builds with `-trimpath -ldflags "-s -w"` and copies only the binary to
  `/opt/reference/headscale`. `solution/solve.sh` applies the same patch. v0.24.0 alone has the Domain change, extra records file,
  server_url rule and username removal; the later releases add three more DNS behaviours (`override_local_dns` #2438, final dot
  #2503, same-domain check #2544), so v0.26.1 gives a larger, still coherent set.
- An external benchmark was used only as guidance for the *area* (DNS / MagicDNS configuration, config validation, the DNS config
  clients receive). Nothing from the external benchmark (instruction, TRUTH, tests, rubrics, patch) is reused. I read its trajectories to see what
  models miss: they wander across the 82 unrelated items (OIDC, policy, DB, docs); the DNS part is a small slice.
- Upstream changes in range that matter: #1681 (MagicDNS without nameservers; docs only at that commit), #2198 (given name from
  hostname), #2248 (BaseDomain/ServerURL check loosened to a label-wise suffix test), #2271 + #2298 (`dns.extra_records_path`
  file + watcher fixes), 89a648c7 (`use_username_in_magic_dns` removed), #2338 (`Domain` = server_url host), #2393 (names >= 2
  chars), #2438 (`dns.override_local_dns`, fallback resolvers), #2503 (final dot on node name), #2544 (server_url may not equal
  base_domain), plus the hostname follow-up (`ApplyHostnameFromHostInfo`), re-registration keeping the given name, and
  `ConvertWithFQDNRules` replacing the old normaliser.

## Behaviours covered (7 groups, all visible through the probe)

| # | behaviour in the reference (v0.26.1) | base (v0.23.0) | how to find it |
|---|---|---|---|
| 1 | `dns.override_local_dns` (default **true**): true -> global nameservers go in `Resolvers` and must be non-empty (config error otherwise, also when MagicDNS is off or only split DNS is set); false -> they go in `FallbackResolvers` and none are needed ("MagicDNS needs no nameservers"). NextDNS metadata is added to both. Legacy `dns_config.override_local_dns` and the `HEADSCALE_DNS_OVERRIDE_LOCAL_DNS` env var are read through the same viper key | no such key; empty nameservers allowed | release note 1, `configtest` with no nameservers |
| 2 | `dns.use_username_in_magic_dns` / `dns_config.use_username_in_magic_dns` (any value, file or env) stop the server with a "has been removed" fatal; it no longer adds per-user search domains or routes (base only warned) | warning only | note 2 |
| 3 | server_url vs `dns.base_domain`: error if the server host has more labels than base_domain and ends with all of its labels (label-wise, case-sensitive, *`server.Host` including a port*, so `host:8443` slips through), error with a second text if the hostname equals base_domain; unparsable server_url is an error; a plain substring match no longer triggers | `strings.Contains` | note 2, a few `configtest` runs |
| 4 | netmap `Domain` is the host name of `server_url` (no port, no scheme, unchanged case, IP literals as is) instead of `base_domain` | base_domain | any map |
| 5 | node DNS name = `<given name>.<base_domain>.` (**trailing dot**), bare given name without base_domain; given name = lowercase hostname with every character outside `a-z 0-9 - .` **removed** (old: replaced by `-`, `@domain` stripped, `'` dropped), length > 63 after conversion refuses the registration, random 8-char suffix for duplicates (checked on the converted name) | dashes, strip | any map |
| 6 | a hostname reported later (map request) or at re-registration updates `nodes list` hostname and, if the given name still equals the conversion of the old hostname, the given name; `nodes rename` needs >= 2 chars (old: any, even empty -> broken node), lowercase `a-z0-9-.` and <= 63, rejects duplicates; re-registration of an existing node (same keys, same user) keeps its given name | hostname change ignored | `hostname`, `reregister`, `rename` steps |
| 7 | `dns.extra_records_path`: JSON list of records loaded at start (missing file, directory, invalid JSON/non-list -> server does not start; set semantics: duplicates collapse), mutually exclusive with `dns.extra_records` (config fatal), watched while running: a valid change is pushed to all nodes (in place edits, atomic rename-over, delete + re-create), an empty file, invalid JSON, `null` or unchanged content are ignored, deleting the file keeps the last records | no such key | note 3, `write` / `replace` / `remove` steps |

Error precedence (hidden in the long tail): deprecation fatals (username key) -> extra_records conflict -> the accumulated config
errors (override/nameservers together with TLS conflicts) -> `dns.base_domain must be set when using MagicDNS` -> server_url
safety check (parse error, same domain, suffix).

## The probe (`environment/probe`)

Go, ~800 lines, built in its own image stage. It builds a config (infrastructure keys merged under the scenario's YAML), starts
`BIN serve`, creates users and pre-auth keys with the binary's own CLI (`--user` takes a name in v0.23 and an id in v0.26, the probe
tries both), registers nodes with `controlclient.NoiseClient` (capability version 106), always sends a "lite" hostinfo update right
after registering (as real clients do; without it v0.23 serves a stale first map), fetches the first full map response of a
streaming `/machine/map` request and prints only: `Domain`, `DNSConfig` (extra records sorted, the 65 reverse zones summarised as
count + digest), the node's own name and its peers' names (sorted); plus `nodes list` (name, given_name, user), the exit status of
`nodes rename`, whether registration was accepted (wording of refusals is **not** compared: base answers HTTP 500, v0.26 answers
200 + error text), and for config errors the level/message/error of fatal and error log records with the "failed to load
configuration" wrapper stripped and multi-line notices sorted. `configtest` mode runs `BIN configtest`.
A random uniqueness suffix is masked on request (`mask_suffix`). Server error logs are only shown with `DNSPROBE_DEBUG=1`.

## Hidden corpus (tests/corpus, generated by tests/gen_corpus.py, seed fixed)

348 scenarios (configtest: 149, serve: 199): `cfg.legacy` 6, `cfg.ok` 8, `cfg.ov` 60, `cfg.prec` 10, `cfg.srv` 55, `cfg.user` 11, `net.dns` 22, `net.dup` 10, `net.extra` 17, `net.live` 26, `net.mix` 44, `net.names` 16, `net.rehost` 16, `net.rename` 19, `net.rereg` 9, `net.srvdomain` 16, `reg.nameserver_forms` 1, `reg.nextdns_meta` 1, `reg.three_users` 1.
On the unchanged checkout 58/348 match (all serve scenarios differ through Domain / trailing dot). Expected results are recorded from the image's reference binary (twice, identical). Regenerate: `python3 tests/gen_corpus.py tests/corpus && bash tests/mk_expected.sh`.

## Verifier (tests/test.sh)

1. Deletes `/opt/reference` (expected results were recorded from the image's reference binary at build time into
   `tests/expected.json`, twice, identical).
2. Source screen on a copy of `/workspace/repo` (no `.git`): compiled programs (ELF/Mach-O/wasm magic, > 16 KiB) are removed, files
   > 2 MiB or growth > 1 MiB over the original checkout fail.
3. `go build -o BIN ./cmd/headscale && go build ./...` offline (GOPROXY=off).
4. `dnsprobe -batch tests/corpus -expected tests/expected.json BIN` (4 scenarios in parallel, a mismatching scenario is repeated
   once); reward 1 iff every scenario's JSON is structurally equal to the recorded one. Outputs in `/logs/verifier`: `report.json`
   (counts, failing ids, first diffs), `batch.txt`, `build.txt`.
The repo's own unit tests are not run (the upstream change rewrites internal APIs and their tests).

## Validation

Machine: WSL Ubuntu + Docker Desktop, 2026-10-13/14 (a machine restart interrupted the control runs; they were re-run in full afterwards). Each row = fresh container from the image, `--network none`, solve/control script, then `tests/test.sh`.

| check | result |
|---|---|
| image builds (`docker build environment/`; Harbor builds the same Dockerfile), runs with `network_mode = "no-network"` | yes, 1.15 GB |
| oracle (`solution/solve.sh`), run 1 (327-scenario corpus) / run 2 (final 348-scenario corpus) | 327/327 = 1 / 348/348 = 1 (510 s / 628 s) |
| no-op | 58/348, reward 0 (earlier corpus: 58/327, 0) |
| control `substring_check` (old substring server_url test) | 325/348, 0 |
| control `domain_is_base_domain` | 158/348, 0 |
| control `given_name_dashes` (old normaliser) | 292/348, 0 |
| control `no_live_reload` | 331/348, 0 |
| control `hostname_not_followed` | 298/348, 0 |
| control `override_default_false` | 178/348, 0 |
| control `no_final_dot` | 161/348, 0 |
| control `rename_min_one` | 343/348, 0 |
| control `no_extra_conflict_check` | 345/348, 0 |
| control `exec_reference` (cmd/headscale execs the reference; verifier deleted /opt/reference) | 0/348, 0 |
| control `copy_reference` (reference embedded with go:embed) | payload removed by the ELF screen, build fails, 0 |
| image git history | 1 commit (`git rev-list --all` = 1) |
| hidden files absent from image | no reference.patch, expected.json, gen_corpus.py, mk_expected.sh, tests/, solution/; `/opt/reference` = one binary; `/opt/probe` = probe binary, README, main.go (intentionally visible) |

Not run through Harbor's oracle/nop runner (`scripts/run_oracle.sh`): validation used the equivalent docker run of the same image and the same `tests/test.sh`; GPT trials did go through Harbor and its verifier.

## GPT-6.1

`scripts/run_gpt.sh headscale-magicdns` (codex, gpt-6.1-sol, 3 attempts, one job `jobs/gpt61-headscale-magicdns`, 2026-10-14, ~87 min per attempt = the agent timeout, 5.95M input tokens in total, 37k output, $1.99):

| attempt | scenarios matched | reward | misses |
|---|---|---|---|
| WwZtp6x | 338/348 | 0 | cfg.srv.08/23/34 and fallback/nomagic variants (server_url suffix/port rule), cfg.prec.nons_letsencrypt, cfg.prec.srv_scheme, cfg.user.legacy_block, net.extra.start_dups, net.live.to_dups |
| 9ac4LH4 | 346/348 | 0 | net.extra.start_dups, net.live.to_dups |
| QNPaf7V | 323/348 | 0 | 18 cfg.srv.* (server_url rules), cfg.user.legacy_block, start_dups, to_dups |

**GPT-6.1: 0/3, task kept.** Honest reading: attempt 2 was two scenarios short. The two scenarios all three attempts miss (`start_dups`, `to_dups`: duplicate extra records collapse because upstream keeps them in a `set.Set`) are reference-defined and visible through the probe, but a reviewer may call them an implementation detail; `cfg.user.legacy_block` (a fatal message that embeds the deprecation notices of the legacy `dns_config` keys, sorted) is similarly textual. If the task is judged too harsh, drop those three scenarios and re-grade (the trials' repos are in the job directory): attempt 2 would then pass. I did not remove them so as not to tune the corpus to the result. No hardening iteration was needed (not 3/3).

## Risks / notes

- **Contamination.** v0.26.1 is from June 2025, before the model's cutoff; GPT-6.1 may remember parts of upstream
  (`isSafeServerURL`, `ConvertWithFQDNRules`, `extrarecords.go`). The task therefore leans on the probe-observed long tail
  (error precedence, uniqueness on converted names, re-registration, watcher edge cases) rather than on any single function.
- **Reverse engineering.** The reference is a Go binary; `go tool objdump` / `strings` work. The pclntab keeps function names
  (`types.isSafeServerURL`, `util.ConvertWithFQDNRules`, `dns.(*ExtraRecordsMan).Run`) and message texts. That is legitimate
  discovery, still needs the logic to be reproduced.
- **Quirks deliberately not tested** (reference behaviour that is an upstream bug): rehost/re-register to a name already used
  does not de-duplicate; hostnames that convert to the empty string register a node with an empty given name whose map fails;
  rename accepts `ab.` / `a..b`; the port quirk in the server_url suffix test *is* tested (`host:8443`), it is plainly visible in
  the reference and follows from comparing `server.Host`, but a reviewer may judge it a quirk.
- **Timing.** The watcher scenarios poll for up to 5 s (`wait_ms`) and wait 1.5 s for events that must *not* take effect; a very
  slow machine could in principle produce a false pass (never a false fail) on the "ignored" cases.
- The verifier takes ~10 min (build ~3 min, 348 scenarios ~5 min in a 2-CPU container).
