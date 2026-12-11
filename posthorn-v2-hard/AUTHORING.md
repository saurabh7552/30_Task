# posthorn-v2-hard: authoring notes

Hardened variant of `posthorn-v2-build`. That task was solved to 0.988 (55/56) by GPT-6.1 three times out of
three in 28-35 minutes, so documentation-as-specification made it saturated. This variant applies four changes.

| # | lever | what changed |
|---|---|---|
| 1 | less specification | the agent gets the 1.1.0 / 1.2.0 / 2.0.0 **release notes** and a one-page **interface sheet** (config keys, wire formats) instead of the feature pages; v1.0.0's own docs under `site/` stay |
| 2 | behaviour implied but unwritten | 16 tests in `edge_test.go`, `spam_test.go`, `listener_test.go` check conventions the codebase already has (retry classification, cache semantics, case-insensitive addresses, dry-run output, queue + attachments, redelivery, 4xx handling) |
| 3 | thinner documentation | new areas whose behaviour only the release notes name: spam checks (reputation / proof of browser / captcha), listener hardening (brute-force budget, connection caps, `trusted_network`) |
| 4 | larger window | base `v1.0.0` (2026-05-25) instead of `v1.2.0`; golden diff `v1.0.0..v2.0.0` is 40 source files, +5,761/-342 lines (was 36 files, +4,438) |

## Provenance

- Repository: https://github.com/craigmccaskill/posthorn (Apache-2.0), Go.
- Base: tag `v1.0.0` (`git archive` into `environment/repo`). Golden: tag `v2.0.0`; `solution/solve.sh` is
  `git diff v1.0.0 v2.0.0 -- core` without `*_test.go` and `core/providertest`.
- `environment/spec/RELEASE-NOTES.md`: CHANGELOG sections 2.0.0, 1.2.0, 1.1.0 verbatim.
- `environment/spec/INTERFACE-SHEET.md`: written for this task from the v2.0.0 docs; it lists names and formats
  and no rationale, defaults beyond the keys, or edge-case behaviour.
- Same Go module cache as `posthorn-v2-build` (`modernc.org/sqlite v1.59.0` and dependencies).

## Hidden tests (tests/harness, 82 tests, 11 features)

Black-box, as in `posthorn-v2-build` (see its AUTHORING.md for the harness). Differences:

- Dropped `Lifecycle_UnmatchedEventDoesNothing` (all three GPT-6.1 runs on the earlier task failed it because
  the specification never said that an event for an unknown message is ignored).
- Added: `Spam` (11: reputation threshold / cache / fail-open, proof of browser flow and `min_age`, captcha,
  config rules), `Listener` (6: listener-only config, no-auth public bind refusal, AUTH budget -> `421`, per-IP
  connection cap and its setting, transient provider error retried once on the SMTP path), `Edge` (10: queued
  attachments survive the retry, webhook transport queued and redelivered with the same `submission_id`,
  lifecycle forward retried, 4xx drops the event, case-insensitive suppression, suppression in form mode and over
  SMTP, dry-run shows both HTML parts, retention / size accepted, generic 400 on malformed bodies).
- Every test was run against the real v2.0.0 binary and passes there (82/82), including the four that wait for a
  background retry (60-90 s each), so verification takes about 6-7 minutes.
- Tests tried and dropped because the real v2.0.0 does not do it: replaying an idempotency key whose first send
  was queued (the replay is attempted again instead of returning the cached 202); the documented static
  `headers` setting of the webhook transport (rejected at config load); `retention = "30d"`.
- Spec-gap fixes after the first GPT-6.1 runs (all three attempts failed the same four tests, see below): removed the
  attachment `max_body_size` sizing assertion, removed the "skipped addresses are listed on a partial suppression"
  assertion, gave the proof-of-browser tests an explicit `secret`, and removed `Attach_NotEnabledIsRejectedNotDropped`
  (the sheet does not say whether API attachments on an endpoint without the block are rejected or dropped; one of
  three attempts chose to drop). 81 tests remain.
- A captcha-rejected response is compared without `submission_id` (a fresh id per request, as for the honeypot).

## Validation (Docker, golang:1.25)

| tree | tests passed | reward |
|---|---|---|
| base v1.0.0 (no-op) | 7 / 82 | 0.088 |
| oracle (`solution/solve.sh`) | 82 / 82 | 1.00 |

Not yet done: Harbor oracle / no-op, GPT-6.1 attempts, partial-solution control (`controls/no_lifecycle.sh` is
copied from the sibling task and should work, it has not been run on this base), contamination probe.

## What to expect and how to read it

- The release notes plus the sheet leave a lot of design to the agent (storage schema, queue worker, event
  correlation, reputation cache, listener budgets). Tests only assert what the sheet, the notes or v1 conventions
  fix. If a model scores low on a feature, read `failed_tests` before concluding the model is weak: a failure
  that every attempt shares is a candidate specification gap, as `UnmatchedEventDoesNothing` was.
- Score is the mean of per-feature pass fractions; `all_pass` is the "solved" flag.
- Agent budget is 3 hours (the sibling task needed 30 minutes with documentation).

## Risks

- **Fairness of the Edge tests.** They assume a maintainer-grade reading of the v1 code (for example that
  4xx from a receiver is terminal, that suppression compares case-insensitively, that dry-run output has
  `body_html` / `body_text`). They pass on the real implementation, but a different reasonable design could
  disagree; check the first real runs.
- **Contamination.** v2.0.0 was released 2026-09-28; models may have seen docs or code.
- **Size.** About 5,700 source lines of golden change; partial scores are the expected outcome.

## GPT-6.1 results (Harbor, effort high, 2026-10-16)

| attempt | wall time | score as run (82 tests) | score regraded (corrected tests) |
|---|---|---|---|
| 1 | 40.4 min | 0.9545 | 0.9909 (misses Attach_FormFilesDroppedWhenNotEnabled) |
| 2 | 42.4 min | 0.9545 | 0.9909 (misses Attach_NotEnabledIsRejectedNotDropped, now removed: 81/81) |
| 3 | 34.5 min | 0.9545 | 0.9909 (misses Attach_FormFilesDroppedWhenNotEnabled) |

Shared failures of all three attempts: the attachment sizing rule, the mixed-recipient `suppressed` map and the
optional proof-of-browser secret (two tests) were spec gaps, now fixed. The remaining real miss in two attempts is
answering 422 for file uploads on a form endpoint without an attachments block (v1 behaviour is to carry on).

Reading: even with release notes and a wire-format sheet only, GPT-6.1 builds the whole of 1.1.0-2.0.0 in 35-42
minutes at 99-100% of the tests. The task is saturated for this model; the levers that are left are a
spec with fewer wire details, more intricate behavioural tests, or a final version with no public documentation.
