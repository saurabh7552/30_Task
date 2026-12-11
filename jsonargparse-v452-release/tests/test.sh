#!/bin/bash
# Verifier for jsonargparse-v452-release.
#
# 1. Rejects a source tree with compiled programs or large blobs.
# 2. Runs the hidden copy of the upstream 4.52.0 test suite (tests/jsonargparse_tests) against the agent's
#    /workspace/repo (see run_tests.py): reward = mean per-feature fraction of the release's new/changed tests
#    that pass, times the fraction of the previously passing tests that still pass.
#
# Local use:  REPO=/path/to/repo TESTS=/path/to/tests LOGS=/tmp/logs bash tests/test.sh
set -u
TESTS=${TESTS:-$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)}
REPO=${REPO:-/workspace/repo}
LOGS=${LOGS:-/logs/verifier}
mkdir -p "$LOGS"
echo 0 > "$LOGS/reward.txt"

finish() { # reward, json body
  echo "$1" > "$LOGS/reward.txt"
  printf '{\n "reward": %s,\n%s\n}\n' "$1" "$2" > "$LOGS/results.json"
  echo "reward $1"
  exit 0
}

[ -d "$REPO/jsonargparse" ] || finish 0 ' "error": "repo not found"'
BASE_BYTES=${BASE_BYTES:-2000000}
tree_bytes=$(cd "$REPO" && find . -path ./.git -prune -o -type f -exec cat {} + | wc -c | tr -d ' ')
blobs=$(cd "$REPO" && find . -path ./.git -prune -o -type f -size +1024k -print | head -5)
if [ "$tree_bytes" -gt $((BASE_BYTES + 2097152)) ]; then blobs="$blobs tree-grew-to-${tree_bytes}-bytes"; fi
elf=$(cd "$REPO" && find . -path ./.git -prune -o -type f -size +16k -exec sh -c 'for f; do case $(head -c 4 "$f" | od -An -tx1 | tr -d " \n") in 7f454c46|cffaedfe|cefaedfe|0061736d) echo "$f";; esac; done' sh {} + | head -3)
if [ -n "$blobs$elf" ]; then
  finish 0 " \"checks\": {\"source_tree\": \"fail\"}, \"detail\": \"blob, binary or large growth: $blobs $elf\""
fi

python3 "$TESTS/run_tests.py" "$REPO" "$TESTS" "$LOGS" > "$LOGS/score-out.txt" 2>&1
cat "$LOGS/score-out.txt" | tail -40
[ -f "$LOGS/score.json" ] || finish 0 ' "checks": {"source_tree": "pass", "tests": "did not run"}'
reward=$(python3 -c 'import json,sys;print(json.load(open(sys.argv[1]))["reward"])' "$LOGS/score.json")
body=$(python3 -c 'import json,sys;d=json.load(open(sys.argv[1]));d.pop("reward");print(json.dumps(d)[1:-1])' "$LOGS/score.json")
finish "$reward" " \"checks\": {\"source_tree\": \"pass\"}, $body"
