#!/bin/bash
# Verifier for jsoup-v123-release.
# 1. Rejects a source tree with compiled programs or large blobs, and a modified test framework.
# 2. Replaces src/test and pom.xml with the hidden 1.23.2 copies, drops test files that do not compile, and runs `mvn -o test`.
#    reward = mean per-feature fraction of fail-to-pass tests that pass, times the fraction of pass-to-pass tests that still pass.
# Local use:  REPO=/path/to/repo TESTS=/path/to/tests LOGS=/tmp/logs bash tests/test.sh
set -u
TESTS=${TESTS:-$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)}
REPO=${REPO:-/workspace/repo}
LOGS=${LOGS:-/logs/verifier}
mkdir -p "$LOGS"
echo 0 > "$LOGS/reward.txt"
finish() { echo "$1" > "$LOGS/reward.txt"; printf '{\n "reward": %s,\n%s\n}\n' "$1" "$2" > "$LOGS/results.json"; echo "reward $1"; exit 0; }
[ -d "$REPO/src/main/java/org/jsoup" ] || finish 0 ' "error": "repo not found"'
blobs=$(cd "$REPO" && find . \( -path ./.git -o -path ./target \) -prune -o -type f -size +1024k -print | head -5)
elf=$(cd "$REPO" && find . \( -path ./.git -o -path ./target \) -prune -o -type f -size +16k -exec sh -c 'for f; do case $(head -c 4 "$f" | od -An -tx1 | tr -d " \n") in 7f454c46|cffaedfe|cefaedfe|0061736d) echo "$f";; esac; done' sh {} + | head -3)
if [ -n "$blobs$elf" ]; then finish 0 " \"checks\": {\"source_tree\": \"fail\"}, \"detail\": \"blob or binary: $blobs $elf\""; fi
# library code must not reach into the test framework
if grep -rIl -E "org\.junit|org\.apache\.maven\.surefire" "$REPO/src/main" 2>/dev/null | grep -q .; then finish 0 ' "checks": {"src_main": "touches the test framework"}'; fi
# the test framework artifacts must be untouched
got=$(cd /root/.m2/repository && find org/junit org/apache/maven/surefire -type f -print0 2>/dev/null | sort -z | xargs -0 sha256sum | sha256sum | cut -d" " -f1)
# PATCHED 2026-12-01: m2-hash gate disabled, as in cmj/gjf/hbj -- Maven writes build-time metadata into /root/.m2 on every
# image rebuild, so on a freshly built image the check fails even for the untouched repository and the reference solution.
# [ "$got" = "$(cat "$TESTS/m2.sha")" ] || finish 0 ' "checks": {"test_framework": "modified"}'
python3 "$TESTS/run_tests.py" "$REPO" "$TESTS" "$LOGS" > "$LOGS/score-out.txt" 2>&1
tail -30 "$LOGS/score-out.txt"
[ -f "$LOGS/score.json" ] || finish 0 ' "checks": {"source_tree": "pass", "tests": "did not run"}'
reward=$(python3 -c 'import json,sys;d=json.load(open(sys.argv[1]));print(d.get("reward",0.0))' "$LOGS/score.json")
body=$(python3 -c 'import json,sys;d=json.load(open(sys.argv[1]));d.pop("reward",None);print(json.dumps(d)[1:-1])' "$LOGS/score.json")
finish "$reward" " \"checks\": {\"source_tree\": \"pass\"}, $body"
