#!/bin/bash
# Verifier for dplyr-v121-release.
# 1. Rejects a source tree with compiled programs or large blobs (src/*.o and src/*.so are ignored) and a modified test framework.
# 2. Replaces tests/ with the hidden 1.2.1 copy (without snapshot files), loads the package from source and runs the
#    testthat suite with the JUnit reporter.
#    reward = mean per-feature fraction of fail-to-pass tests that pass, times the fraction of pass-to-pass tests that still pass.
# Local use:  REPO=/path/to/repo TESTS=/path/to/tests LOGS=/tmp/logs bash tests/test.sh
set -u
TESTS=${TESTS:-$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)}
REPO=${REPO:-/workspace/repo}
LOGS=${LOGS:-/logs/verifier}
export NOT_CRAN=true
mkdir -p "$LOGS"
echo 0 > "$LOGS/reward.txt"
finish() { echo "$1" > "$LOGS/reward.txt"; printf '{\n "reward": %s,\n%s\n}\n' "$1" "$2" > "$LOGS/results.json"; echo "reward $1"; exit 0; }
[ -f "$REPO/DESCRIPTION" ] || finish 0 ' "error": "repo not found"'
files=$(cd "$REPO" && { git -c core.fsmonitor=false ls-files -o --exclude-standard; git -c core.fsmonitor=false diff --no-ext-diff --name-only HEAD; } 2>/dev/null | grep -v -E '^src/.*\.(o|so)$')
blobs=$(cd "$REPO" && for f in $files; do [ -f "$f" ] && [ "$(stat -c %s "$f")" -gt 1048576 ] && echo "$f"; done | head -5)
elf=$(cd "$REPO" && for f in $files; do [ -f "$f" ] && [ "$(stat -c %s "$f")" -gt 16384 ] && case $(head -c 4 "$f" | od -An -tx1 | tr -d " \n") in 7f454c46|cffaedfe|cefaedfe) echo "$f";; esac; done | head -3)
if [ -n "$blobs$elf" ]; then finish 0 " \"checks\": {\"source_tree\": \"fail\"}, \"detail\": \"blob or binary: $blobs $elf\""; fi
# the test framework packages must be untouched
got=$(cd /usr/local/lib/R/site-library && find testthat pkgload -type f -print0 2>/dev/null | sort -z | xargs -0 sha256sum | sha256sum | cut -d" " -f1)
[ "$got" = "$(cat "$TESTS/rpkgs.sha")" ] || finish 0 ' "checks": {"test_framework": "modified"}'
python3 "$TESTS/run_tests.py" "$REPO" "$TESTS" "$LOGS" > "$LOGS/score-out.txt" 2>&1
tail -30 "$LOGS/score-out.txt"
[ -f "$LOGS/score.json" ] || finish 0 ' "checks": {"source_tree": "pass", "tests": "did not run"}'
reward=$(python3 -c 'import json,sys;d=json.load(open(sys.argv[1]));print(d.get("reward",0.0))' "$LOGS/score.json")
body=$(python3 -c 'import json,sys;d=json.load(open(sys.argv[1]));d.pop("reward",None);print(json.dumps(d)[1:-1])' "$LOGS/score.json")
finish "$reward" " \"checks\": {\"source_tree\": \"pass\"}, $body"
