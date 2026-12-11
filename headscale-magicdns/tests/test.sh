#!/bin/bash
# Verifier for headscale-magicdns.
#
# 1. Deletes the reference binary (/opt/reference). The expected results of every hidden scenario were recorded
#    from it when the task was built (tests/expected.json), so it is not needed here.
# 2. Screens the candidate source tree (/workspace/repo): no compiled programs, no big blobs, bounded growth.
# 3. Builds the candidate (offline): cmd/headscale, then everything.
# 4. Runs every scenario of tests/corpus with `dnsprobe -batch` against the candidate and compares the printed
#    JSON structurally with tests/expected.json (a scenario that does not match is repeated once).
# reward = 1 iff the build succeeds and every scenario matches.
#
# Local use:
#   REPO=<tree> TESTS=<tests dir> LOGS=<dir> PROBE=<dnsprobe> KEEP_REF=1 bash tests/test.sh
set -u
TESTS=${TESTS:-$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)}
REPO=${REPO:-/workspace/repo}
LOGS=${LOGS:-/logs/verifier}
PROBE=${PROBE:-/opt/probe/dnsprobe}
KEEP_REF=${KEEP_REF:-0}
PARALLEL=${PARALLEL:-4}
mkdir -p "$LOGS"
echo 0 > "$LOGS/reward.txt"
export GOTOOLCHAIN=${GOTOOLCHAIN:-local} CGO_ENABLED=0 GOFLAGS=-buildvcs=false
[ -n "${GOPROXY:-}" ] || export GOPROXY=off
export NO_COLOR=1 TERM=dumb
unset HEADSCALE_CONFIG

WORK=$(mktemp -d "${TMPDIR:-/tmp}/hsparity.XXXXXX")
trap 'rm -rf "$WORK"' EXIT

finish() { # reward, json body
  echo "$1" > "$LOGS/reward.txt"
  printf '{\n "reward": %s,\n%s\n}\n' "$1" "$2" > "$LOGS/results.json"
  echo "reward $1"
  exit 0
}

# ---- 1. the reference must not be around ------------------------------------------------------
if [ "$KEEP_REF" != 1 ]; then rm -rf /opt/reference; fi
[ -x "$PROBE" ] || finish 0 ' "error": "probe not found"'
[ -f "$TESTS/expected.json" ] || finish 0 ' "error": "expected.json missing"'

# ---- 2. source tree sanity ----------------------------------------------------------------------
SRC="$WORK/src"; mkdir -p "$SRC"
[ -d "$REPO" ] || finish 0 ' "error": "repo not found"'
(cd "$REPO" && tar --exclude=.git -cf - .) | (cd "$SRC" && tar -xf -)
# Compiled programs (e.g. the ./headscale that `go build` can leave behind) are removed, not penalised: the
# verifier rebuilds from source. Embedding the reference is caught by size: the tree may grow by at most
# 1 MiB over the original checkout.
(cd "$SRC" && find . -type f -size +16k -exec sh -c 'for f; do case $(head -c 4 "$f" | od -An -tx1 | tr -d " \n") in 7f454c46|cffaedfe|cefaedfe|0061736d) rm -f "$f"; echo "removed compiled file $f";; esac; done' sh {} +)
BASE_BYTES=1844871
tree_bytes=$(cd "$SRC" && find . -type f -exec cat {} + | wc -c | tr -d ' ')
blobs=$(cd "$SRC" && find . -type f -size +2048k | head -5)
if [ "$tree_bytes" -gt $((BASE_BYTES + 1048576)) ]; then blobs="$blobs tree-grew-to-${tree_bytes}-bytes"; fi
if [ -n "$blobs" ]; then
  echo "large blobs: $blobs"
  finish 0 " \"checks\": {\"source_tree\": \"fail\"}, \"detail\": \"blob over 2 MiB or source tree grown by more than 1 MiB: $blobs\""
fi

# ---- 3. build -------------------------------------------------------------------------------------
BIN="$WORK/headscale-under-test"
if ! (cd "$SRC" && go build -o "$BIN" ./cmd/headscale && go build ./...) > "$LOGS/build.txt" 2>&1; then
  tail -30 "$LOGS/build.txt"
  finish 0 ' "checks": {"source_tree": "pass", "build": "fail"}'
fi
rm -rf "$SRC"

# ---- 4. scenarios ------------------------------------------------------------------------------------
cd "$WORK"
"$PROBE" -batch "$TESTS/corpus" -expected "$TESTS/expected.json" -report "$LOGS/report.json" -parallel "$PARALLEL" -retries 1 "$BIN" | tee "$LOGS/batch.txt"
rc=${PIPESTATUS[0]}
detail=$(head -c 3000 "$LOGS/report.json" 2>/dev/null | tr '\n' ' ' | sed 's/"/\\"/g')
if [ "$rc" = 0 ]; then
  finish 1 ' "checks": {"source_tree": "pass", "build": "pass", "differential": "pass"}'
fi
finish 0 " \"checks\": {\"source_tree\": \"pass\", \"build\": \"pass\", \"differential\": \"fail\"}, \"batch\": \"$(tr '\n' ' ' < "$LOGS/batch.txt" | sed 's/"/\\"/g')\""
