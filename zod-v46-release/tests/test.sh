#!/bin/bash
# Verifier for zod-v46-release.
# 1. Rejects a source tree with compiled programs or large blobs.
# 2. Replaces every test file under packages/zod/src with the hidden v4.6.7 copy and runs vitest (no typecheck).
#    reward = mean per-feature fraction of fail-to-pass tests that pass, times the fraction of pass-to-pass tests that still pass.
# Local use:  REPO=/path/to/repo TESTS=/path/to/tests LOGS=/tmp/logs bash tests/test.sh
set -u
TESTS=${TESTS:-$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)}
REPO=${REPO:-/workspace/repo}
LOGS=${LOGS:-/logs/verifier}
mkdir -p "$LOGS"
echo 0 > "$LOGS/reward.txt"
finish() { echo "$1" > "$LOGS/reward.txt"; printf '{\n "reward": %s,\n%s\n}\n' "$1" "$2" > "$LOGS/results.json"; echo "reward $1"; exit 0; }
[ -d "$REPO/packages/zod/src" ] || finish 0 ' "error": "repo not found"'
blobs=$(cd "$REPO" && find . \( -path ./.git -o -path '*/node_modules' \) -prune -o -type f -size +1024k -print | head -5)
elf=$(cd "$REPO" && find . \( -path ./.git -o -path '*/node_modules' \) -prune -o -type f -size +16k -exec sh -c 'for f; do case $(head -c 4 "$f" | od -An -tx1 | tr -d " \n") in 7f454c46|cffaedfe|cefaedfe|0061736d) echo "$f";; esac; done' sh {} + | head -3)
if [ -n "$blobs$elf" ]; then finish 0 " \"checks\": {\"source_tree\": \"fail\"}, \"detail\": \"blob or binary: $blobs $elf\""; fi
# the test runner packages must be untouched
got=$(cd "$REPO/node_modules/.pnpm" 2>/dev/null && find vitest@* @vitest+* esbuild@* -type f ! -name "*.tsbuildinfo" -print0 2>/dev/null | sort -z | xargs -0 sha256sum | sha256sum | cut -d" " -f1)
[ "$got" = "$(cat "$TESTS/vitest.sha")" ] || finish 0 ' "checks": {"test_runner": "modified"}'
python3 "$TESTS/run_tests.py" "$REPO" "$TESTS" "$LOGS" > "$LOGS/score-out.txt" 2>&1
tail -30 "$LOGS/score-out.txt"
[ -f "$LOGS/score.json" ] || finish 0 ' "checks": {"source_tree": "pass", "tests": "did not run"}'
reward=$(python3 -c 'import json,sys;print(json.load(open(sys.argv[1]))["reward"])' "$LOGS/score.json")
body=$(python3 -c 'import json,sys;d=json.load(open(sys.argv[1]));d.pop("reward");print(json.dumps(d)[1:-1])' "$LOGS/score.json")
finish "$reward" " \"checks\": {\"source_tree\": \"pass\"}, $body"
