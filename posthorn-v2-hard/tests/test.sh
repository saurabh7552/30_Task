#!/bin/bash
# Verifier for posthorn-v2-build.
#
# 1. Rejects a source tree with compiled programs, vendored dependencies or large blobs.
# 2. Builds the agent's `posthorn` binary from a copy of /workspace/repo/core (offline).
# 3. Runs the black-box harness (tests/harness): it starts the binary against mock providers and drives
#    it over HTTP, SMTP and the CLI. Only documented behaviour is asserted.
# 4. tests/score turns the per-test results into per-feature pass fractions.
#
# reward = mean over features of (tests passed / tests in the feature), 0..1.
# results.json also carries all_pass (the "solved" flag used by the 0-2/3 gate).
#
# Local use:
#   REPO=/path/to/repo TESTS=/path/to/tests LOGS=/tmp/logs bash tests/test.sh
set -u
TESTS=${TESTS:-$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)}
REPO=${REPO:-/workspace/repo}
LOGS=${LOGS:-/logs/verifier}
mkdir -p "$LOGS"
echo 0 > "$LOGS/reward.txt"
export GOTOOLCHAIN=${GOTOOLCHAIN:-local} CGO_ENABLED=0 GOFLAGS=-buildvcs=false
[ -n "${GOPROXY:-}" ] || export GOPROXY=off

WORK=$(mktemp -d "${TMPDIR:-/tmp}/phv.XXXXXX")
trap 'rm -rf "$WORK"' EXIT

finish() { # reward, json body
  echo "$1" > "$LOGS/reward.txt"
  printf '{\n "reward": %s,\n%s\n}\n' "$1" "$2" > "$LOGS/results.json"
  echo "reward $1"
  exit 0
}

# ---- 1. source tree sanity -----------------------------------------------------
SRC="$WORK/src"; mkdir -p "$SRC"
[ -d "$REPO/core" ] || finish 0 ' "error": "repo/core not found"'
(cd "$REPO" && tar --exclude=.git -cf - .) | (cd "$SRC" && tar -xf -)
(cd "$SRC" && find . -type f -size +16k -exec sh -c 'for f; do case $(head -c 4 "$f" | od -An -tx1 | tr -d " \n") in 7f454c46|cffaedfe|cefaedfe|0061736d) rm -f "$f"; echo "removed compiled file $f";; esac; done' sh {} +)
BASE_BYTES=${BASE_BYTES:-1358748}   # size of the original checkout, see AUTHORING.md
tree_bytes=$(cd "$SRC" && find . -type f -exec cat {} + | wc -c | tr -d ' ')
blobs=$(cd "$SRC" && find . -type f -size +1024k | head -5)
[ -d "$SRC/core/vendor" ] && blobs="$blobs core/vendor"
if [ "$tree_bytes" -gt $((BASE_BYTES + 2097152)) ]; then blobs="$blobs tree-grew-to-${tree_bytes}-bytes"; fi
if [ -n "$blobs" ]; then
  finish 0 " \"checks\": {\"source_tree\": \"fail\"}, \"detail\": \"vendored dependencies, blob over 1 MiB, or tree grown by more than 2 MiB: $blobs\""
fi

# ---- 2. build -----------------------------------------------------------------
BIN="$WORK/posthorn"
if ! (cd "$SRC/core" && go build ./... && go build -o "$BIN" ./cmd/posthorn) > "$LOGS/build.txt" 2>&1; then
  tail -30 "$LOGS/build.txt"
  finish 0 ' "checks": {"source_tree": "pass", "build": "fail"}'
fi
rm -rf "$SRC"

# ---- 3. black-box harness ----------------------------------------------------------
cp -R "$TESTS/harness" "$WORK/harness"
(cd "$TESTS/score" && go build -o "$WORK/score" .) || finish 0 ' "error": "scorer build failed (verifier bug)"'
(cd "$WORK/harness" && POSTHORN_BIN="$BIN" timeout 1500 go test -json -count=1 -timeout 24m ./... > "$WORK/go-test.json" 2> "$LOGS/harness-stderr.txt")
cp "$WORK/go-test.json" "$LOGS/go-test.json"

# ---- 4. score -------------------------------------------------------------------------
# the harness folder lists every required test; any test without a final result is scored as failed
"$WORK/score" "$TESTS/harness" < "$WORK/go-test.json" > "$WORK/score.json"
cp "$WORK/score.json" "$LOGS/score.json"
cat "$WORK/score.json"
reward=$(sed -n 's/^ "score": \([0-9.]*\),*/\1/p' "$WORK/score.json" | head -1)
[ -n "$reward" ] || reward=0
body=$(sed -e '1d' -e '$d' "$WORK/score.json" | sed 's/^/ /')
finish "$reward" " \"checks\": {\"source_tree\": \"pass\", \"build\": \"pass\"},
$body"
