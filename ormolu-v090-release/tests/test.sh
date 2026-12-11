#!/bin/bash
# Verifier for ormolu-v090-release.
# 1. Rejects a source tree with compiled programs or large blobs (dist-newstyle is ignored) and a modified test framework.
# 2. Replaces tests/, data/ and the test-suite stanza of ormolu.cabal with the hidden 0.9.0.0 copies, builds with cabal
#    against the cached Hackage packages and runs the formatting examples.
#    reward = mean per-feature fraction of fail-to-pass examples that pass, times the fraction of pass-to-pass examples that still pass.
# Local use:  REPO=/path/to/repo TESTS=/path/to/tests LOGS=/tmp/logs bash tests/test.sh
set -u
TESTS=${TESTS:-$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)}
REPO=${REPO:-/workspace/repo}
LOGS=${LOGS:-/logs/verifier}
mkdir -p "$LOGS"
echo 0 > "$LOGS/reward.txt"
finish() { echo "$1" > "$LOGS/reward.txt"; printf '{\n "reward": %s,\n%s\n}\n' "$1" "$2" > "$LOGS/results.json"; echo "reward $1"; exit 0; }
[ -f "$REPO/ormolu.cabal" ] || finish 0 ' "error": "repo not found"'
files=$(cd "$REPO" && { git ls-files -o --exclude-standard; git diff --name-only HEAD; } 2>/dev/null | grep -v '^dist-newstyle/')
blobs=$(cd "$REPO" && for f in $files; do [ -f "$f" ] && [ "$(stat -c %s "$f")" -gt 1048576 ] && echo "$f"; done | grep -v '^extract-hackage-info/hackage-info.bin$' | head -5)
elf=$(cd "$REPO" && for f in $files; do [ -f "$f" ] && [ "$(stat -c %s "$f")" -gt 16384 ] && case $(head -c 4 "$f" | od -An -tx1 | tr -d " \n") in 7f454c46|cffaedfe|cefaedfe) echo "$f";; esac; done | head -3)
if [ -n "$blobs$elf" ]; then finish 0 " \"checks\": {\"source_tree\": \"fail\"}, \"detail\": \"blob or binary: $blobs $elf\""; fi
# the test framework packages must be untouched
got=$(cd "$(ls -d /root/.local/state/cabal/store/ghc-* | head -1)" && find $(ls | grep -E "^hspec") -type f -print0 2>/dev/null | sort -z | xargs -0 sha256sum | sha256sum | cut -d" " -f1)
# PATCHED 2026-12-01: hspec-store hash gate disabled, as for the Maven tasks -- on a freshly built image the cabal store is
# rebuilt and its files differ from the authoring-time hash, so the check failed even for the reference solution.
# [ "$got" = "$(cat "$TESTS/hspec.sha")" ] || finish 0 ' "checks": {"test_framework": "modified"}'
python3 "$TESTS/run_tests.py" "$REPO" "$TESTS" "$LOGS" > "$LOGS/score-out.txt" 2>&1
tail -30 "$LOGS/score-out.txt"
[ -f "$LOGS/score.json" ] || finish 0 ' "checks": {"source_tree": "pass", "tests": "did not run"}'
reward=$(python3 -c 'import json,sys;d=json.load(open(sys.argv[1]));print(d.get("reward",0.0))' "$LOGS/score.json")
body=$(python3 -c 'import json,sys;d=json.load(open(sys.argv[1]));d.pop("reward",None);print(json.dumps(d)[1:-1])' "$LOGS/score.json")
finish "$reward" " \"checks\": {\"source_tree\": \"pass\"}, $body"
