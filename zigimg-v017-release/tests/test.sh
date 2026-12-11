#!/bin/bash
# Verifier for zigimg-v017-release.
# 1. Rejects a source tree with compiled programs or large blobs (zig-out and .zig-cache are ignored) and a modified toolchain test runner.
# 2. Replaces tests/ and the trailing `test { ... }` block of zigimg.zig with the hidden copies, builds with Zig 0.17.0
#    (test blocks that do not compile are cut out; a library that does not compile scores 0) and runs the test binary.
#    reward = mean per-feature fraction of fail-to-pass tests that pass, times the fraction of pass-to-pass tests that still pass.
# Local use:  REPO=/path/to/repo TESTS=/path/to/tests LOGS=/tmp/logs bash tests/test.sh
set -u
TESTS=${TESTS:-$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)}
REPO=${REPO:-/workspace/repo}
LOGS=${LOGS:-/logs/verifier}
mkdir -p "$LOGS"
echo 0 > "$LOGS/reward.txt"
finish() { echo "$1" > "$LOGS/reward.txt"; printf '{\n "reward": %s,\n%s\n}\n' "$1" "$2" > "$LOGS/results.json"; echo "reward $1"; exit 0; }
[ -f "$REPO/zigimg.zig" ] || finish 0 ' "error": "repo not found"'
files=$(cd "$REPO" && { git ls-files -o --exclude-standard; git diff --name-only HEAD; } 2>/dev/null | grep -v '^zig-out/\|^\.zig-cache/')
blobs=$(cd "$REPO" && for f in $files; do [ -f "$f" ] && [ "$(stat -c %s "$f")" -gt 1048576 ] && echo "$f"; done | head -5)
elf=$(cd "$REPO" && for f in $files; do [ -f "$f" ] && [ "$(stat -c %s "$f")" -gt 16384 ] && case $(head -c 4 "$f" | od -An -tx1 | tr -d " \n") in 7f454c46|cffaedfe|cefaedfe) echo "$f";; esac; done | head -3)
if [ -n "$blobs$elf" ]; then finish 0 " \"checks\": {\"source_tree\": \"fail\"}, \"detail\": \"blob or binary: $blobs $elf\""; fi
# the toolchain's test runner must be untouched
got=$(cd /opt/zig-0.17.0 && sha256sum zig lib/compiler/test_runner.zig lib/std/testing.zig | sha256sum | cut -d" " -f1)
[ "$got" = "$(cat "$TESTS/zig.sha")" ] || finish 0 ' "checks": {"toolchain": "modified"}'
python3 "$TESTS/run_tests.py" "$REPO" "$TESTS" "$LOGS" > "$LOGS/score-out.txt" 2>&1
tail -30 "$LOGS/score-out.txt"
[ -f "$LOGS/score.json" ] || finish 0 ' "checks": {"source_tree": "pass", "tests": "did not run"}'
reward=$(python3 -c 'import json,sys;d=json.load(open(sys.argv[1]));print(d.get("reward",0.0))' "$LOGS/score.json")
body=$(python3 -c 'import json,sys;d=json.load(open(sys.argv[1]));d.pop("reward",None);print(json.dumps(d)[1:-1])' "$LOGS/score.json")
finish "$reward" " \"checks\": {\"source_tree\": \"pass\"}, $body"
