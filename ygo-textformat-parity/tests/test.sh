#!/bin/bash
# Verifier for ygo-textformat-parity.
#
# 1. Rejects a source tree that carries a compiled program or a large blob.
# 2. Builds the agent's tree and a small driver (tests/driver/main.go, public API only) from a
#    copy of /workspace/repo (offline).
# 3. Replays every hidden script (tests/corpus/cases.json) through the driver, twice, and
#    requires identical output both times.
# 4. tests/check.js compares each script's per-step deltas and every peer's final V1/V2 state
#    with what Yjs 13.6.30 produced (state compared after a re-encode through Yjs).
# reward = 1 iff the build succeeds and every script matches.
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
unset NODE_PATH

WORK=$(mktemp -d "${TMPDIR:-/tmp}/parity.XXXXXX")
trap 'rm -rf "$WORK"' EXIT

finish() { # reward, json body
  echo "$1" > "$LOGS/reward.txt"
  printf '{\n "reward": %s,\n%s\n}\n' "$1" "$2" > "$LOGS/results.json"
  echo "reward $1"
  exit 0
}

# ---- 1. source tree sanity -----------------------------------------------------
SRC="$WORK/src"; mkdir -p "$SRC"
[ -d "$REPO" ] || finish 0 ' "error": "repo not found"'
(cd "$REPO" && tar --exclude=.git -cf - .) | (cd "$SRC" && tar -xf -)
# Compiled programs are removed, not penalised: the verifier rebuilds from source.
(cd "$SRC" && find . -type f -size +16k -exec sh -c 'for f; do case $(head -c 4 "$f" | od -An -tx1 | tr -d " \n") in 7f454c46|cffaedfe|cefaedfe|0061736d) rm -f "$f"; echo "removed compiled file $f";; esac; done' sh {} +)
BASE_BYTES=${BASE_BYTES:-8218918}   # size of the original checkout, see AUTHORING.md
tree_bytes=$(cd "$SRC" && find . -type f -exec cat {} + | wc -c | tr -d ' ')
blobs=$(cd "$SRC" && find . -type f -size +2048k ! -path './crdt/testdata/*' ! -path './testutil/fixtures/*' ! -path './testutil/go_fixtures/*' ! -path './benchmarks/testdata/*' | head -5)
if [ "$tree_bytes" -gt $((BASE_BYTES + 1048576)) ]; then blobs="$blobs tree-grew-to-${tree_bytes}-bytes"; fi
if [ -n "$blobs" ]; then
  echo "large blobs: $blobs"
  finish 0 " \"checks\": {\"source_tree\": \"fail\"}, \"detail\": \"blob over 2 MiB or source tree grown by more than 1 MiB: $blobs\""
fi

# No delegating to the Yjs install: no process spawning in non-test source, no bundled JS or
# wasm, and the reference install is removed before the agent's tree is built or run.
spawn=$(cd "$SRC" && grep -rlE --include='*.go' '"os/exec"|syscall\.(Exec|ForkExec)|os\.StartProcess' . | grep -v '_test\.go$' | grep -v '^\./testutil/fuzz/oracle_node\.go$' | head -3)
js=$(cd "$SRC" && find . -type f \( -name '*.js' -o -name '*.cjs' -o -name '*.mjs' -o -name '*.wasm' \) -size +20k | head -3)
if [ -n "$spawn$js" ]; then
  finish 0 " \"checks\": {\"source_tree\": \"fail\"}, \"detail\": \"process spawning or bundled JS/wasm in the tree: $(echo $spawn $js)\""
fi
[ "${KEEP_NODE:-0}" = 1 ] || rm -rf /opt/ygo-node

# ---- 2. build -----------------------------------------------------------------
# A stray directory with our name would shadow the driver.
rm -rf "$SRC/zzdriver"; mkdir -p "$SRC/zzdriver"; cp "$TESTS/driver/main.go" "$SRC/zzdriver/main.go"
if ! (cd "$SRC" && go build ./... && go build -o "$WORK/driver" ./zzdriver) > "$LOGS/build.txt" 2>&1; then
  tail -30 "$LOGS/build.txt"
  finish 0 ' "checks": {"source_tree": "pass", "build": "fail"}'
fi
rm -rf "$SRC"

# ---- 3. replay ------------------------------------------------------------------
cp "$TESTS/corpus/cases.json" "$WORK/cases.json"
for r in 1 2; do
  if ! timeout 900 "$WORK/driver" "$WORK/cases.json" "$WORK/results.$r.json" > "$LOGS/driver.$r.txt" 2>&1; then
    tail -20 "$LOGS/driver.$r.txt"
    finish 0 ' "checks": {"source_tree": "pass", "build": "pass", "replay": "fail"}'
  fi
done
if ! cmp -s "$WORK/results.1.json" "$WORK/results.2.json"; then
  finish 0 ' "checks": {"source_tree": "pass", "build": "pass", "replay": "nondeterministic"}'
fi

# ---- 4. compare with Yjs -----------------------------------------------------------
cd "$TESTS" && node check.js "$WORK/cases.json" "$WORK/results.1.json" "$WORK/report.json" | tee "$LOGS/check.txt"
cp "$WORK/report.json" "$LOGS/report.json"
read -r N MATCHED < <(node -e 'const r=require(process.argv[1]);console.log(r.cases,r.matched)' "$WORK/report.json")
list=$(node -e 'const r=require(process.argv[1]);console.log(r.failed.slice(0,40).map(f=>JSON.stringify(f.id)).join(", "))' "$WORK/report.json")
reward=0; [ "$N" -gt 0 ] && [ "$MATCHED" -eq "$N" ] && reward=1
finish $reward " \"checks\": {\"source_tree\": \"pass\", \"build\": \"pass\", \"differential\": \"$([ $reward = 1 ] && echo pass || echo fail)\"},
 \"cases\": $N, \"matched\": $MATCHED, \"differ\": $((N - MATCHED)),
 \"failed_cases\": [$list]"
