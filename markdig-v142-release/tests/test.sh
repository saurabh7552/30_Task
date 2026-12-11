#!/bin/bash
# Verifier for markdig-v142-release.
# 1. Rejects a source tree with compiled programs or large blobs (bin/obj are ignored) and a modified test framework.
# 2. Replaces src/Markdig.Tests, src/SpecFileGen and src/Directory.Packages.props with the hidden 1.4.2 copies,
#    builds with the agent's library sources (test code that does not compile is cut out) and runs the net10.0 tests.
#    reward = mean per-feature fraction of fail-to-pass tests that pass, times the fraction of pass-to-pass tests that still pass.
# Local use:  REPO=/path/to/repo TESTS=/path/to/tests LOGS=/tmp/logs bash tests/test.sh
set -u
TESTS=${TESTS:-$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)}
REPO=${REPO:-/workspace/repo}
LOGS=${LOGS:-/logs/verifier}
mkdir -p "$LOGS"
echo 0 > "$LOGS/reward.txt"
finish() { echo "$1" > "$LOGS/reward.txt"; printf '{\n "reward": %s,\n%s\n}\n' "$1" "$2" > "$LOGS/results.json"; echo "reward $1"; exit 0; }
[ -f "$REPO/src/Markdig/Markdig.csproj" ] || finish 0 ' "error": "repo not found"'
files=$(cd "$REPO" && { git ls-files -o --exclude-standard; git diff --name-only HEAD; } 2>/dev/null | grep -v '/bin/\|/obj/')
blobs=$(cd "$REPO" && for f in $files; do [ -f "$f" ] && [ "$(stat -c %s "$f")" -gt 1048576 ] && echo "$f"; done | head -5)
elf=$(cd "$REPO" && for f in $files; do [ -f "$f" ] && [ "$(stat -c %s "$f")" -gt 16384 ] && case $(head -c 4 "$f" | od -An -tx1 | tr -d " \n") in 7f454c46|cffaedfe|cefaedfe|4d5a9000|4d5a0000) echo "$f";; esac; done | head -3)
if [ -n "$blobs$elf" ]; then finish 0 " \"checks\": {\"source_tree\": \"fail\"}, \"detail\": \"blob or binary: $blobs $elf\""; fi
# the test framework packages must be untouched
got=$(cd /root/.nuget/packages && find nunit* microsoft.net.test.sdk microsoft.testplatform* -type f -print0 2>/dev/null | sort -z | xargs -0 sha256sum | sha256sum | cut -d" " -f1)
[ "$got" = "$(cat "$TESTS/nuget.sha")" ] || finish 0 ' "checks": {"test_framework": "modified"}'
python3 "$TESTS/run_tests.py" "$REPO" "$TESTS" "$LOGS" > "$LOGS/score-out.txt" 2>&1
tail -30 "$LOGS/score-out.txt"
[ -f "$LOGS/score.json" ] || finish 0 ' "checks": {"source_tree": "pass", "tests": "did not run"}'
reward=$(python3 -c 'import json,sys;d=json.load(open(sys.argv[1]));print(d.get("reward",0.0))' "$LOGS/score.json")
body=$(python3 -c 'import json,sys;d=json.load(open(sys.argv[1]));d.pop("reward",None);print(json.dumps(d)[1:-1])' "$LOGS/score.json")
finish "$reward" " \"checks\": {\"source_tree\": \"pass\"}, $body"
