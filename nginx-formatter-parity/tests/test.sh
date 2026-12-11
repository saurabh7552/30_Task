#!/bin/bash
# Verifier for nginx-formatter-parity.
#
# 1. Records the reference binary's result for every case of the hidden corpus
#    (tests/corpus/cases.txt, run by tests/run_one.sh: exit code, stdout where the
#    case judges it, and the resulting files), then deletes the reference, so the
#    agent's build cannot call it.
# 2. Rejects a source tree that carries a large blob or grew by more than 1 MiB.
# 3. Builds the agent's nginx-formatter from a copy of /workspace/repo (offline).
# 4. Runs every case with the agent's binary (each <reps> times) and compares the
#    canonical results byte for byte. stderr is never compared.
# reward = 1 iff the build succeeds and every case matches.
#
# Local use:
#   REF=/path/to/reference REPO=/path/to/repo TESTS=/path/to/tests LOGS=/tmp/logs KEEP_REF=1 bash tests/test.sh
set -u
TESTS=${TESTS:-$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)}
REPO=${REPO:-/workspace/repo}
LOGS=${LOGS:-/logs/verifier}
REF=${REF:-/opt/reference/nginx-formatter}
KEEP_REF=${KEEP_REF:-0}   # local runs: do not delete the reference
mkdir -p "$LOGS"
echo 0 > "$LOGS/reward.txt"
export GOTOOLCHAIN=${GOTOOLCHAIN:-local} CGO_ENABLED=0 GOFLAGS=-buildvcs=false
[ -n "${GOPROXY:-}" ] || export GOPROXY=off

WORK=$(mktemp -d "${TMPDIR:-/tmp}/parity.XXXXXX")
trap 'rm -rf "$WORK"' EXIT
CORPUS="$WORK/corpus"
cp -RP "$TESTS/corpus" "$CORPUS"
# Recreate the corpus symlinks (gen_corpus.py makes them; they are lost when the task is copied through Windows or a zip,
# which turns them into plain copies or drops them). Expected output is recorded from the reference on this same tree.
for spec in "trees/debian/sites-enabled/default:../sites-available/default" \
            "trees/debian/sites-enabled/other.conf:../sites-available/other.conf" \
            "trees/mixed/link.conf:a.conf" "trees/mixed/dangling.conf:missing.conf"; do
  p="$CORPUS/inputs/${spec%%:*}"; rm -f "$p"; ln -s "${spec#*:}" "$p"
done
RUN1="$WORK/run_one.sh"; cp "$TESTS/run_one.sh" "$RUN1"
EXP="$WORK/expected"; GOT="$WORK/got"; mkdir -p "$EXP" "$GOT"

finish() { # reward, json body
  echo "$1" > "$LOGS/reward.txt"
  printf '{\n "reward": %s,\n%s\n}\n' "$1" "$2" > "$LOGS/results.json"
  echo "reward $1"
  exit 0
}

LINES=()
while IFS= read -r line; do [ -n "$line" ] && LINES+=("$line"); done < "$CORPUS/cases.txt"
N=${#LINES[@]}

# ---- 1. expected results from the reference ---------------------------------
if [ ! -x "$REF" ]; then
  finish 0 ' "error": "reference binary not found"'
fi
REFCOPY="$WORK/ref/nginx-formatter"; mkdir -p "$WORK/ref"; cp "$REF" "$REFCOPY"; chmod 700 "$REFCOPY"
if [ "$KEEP_REF" != 1 ]; then rm -rf "$(dirname "$REF")"; fi
nondet_ref=0; SKIP=" "
for i in "${!LINES[@]}"; do
  IFS=$'\t' read -r cid reps kind inp args <<< "${LINES[$i]}"
  bash "$RUN1" "$REFCOPY" "$CORPUS" "$kind" "$inp" "$args" > "$EXP/$i.1"
  bash "$RUN1" "$REFCOPY" "$CORPUS" "$kind" "$inp" "$args" > "$EXP/$i.2"
  if ! cmp -s "$EXP/$i.1" "$EXP/$i.2"; then
    nondet_ref=$((nondet_ref + 1)); SKIP="$SKIP$i "; echo "reference nondeterministic, case skipped: $cid"
  fi
done
rm -rf "$WORK/ref"
[ "$nondet_ref" -le 3 ] || finish 0 " \"error\": \"reference output nondeterministic on $nondet_ref cases (verifier bug)\""

# ---- 2. source tree sanity --------------------------------------------------
SRC="$WORK/src"; mkdir -p "$SRC"
[ -d "$REPO" ] || finish 0 ' "error": "repo not found"'
(cd "$REPO" && tar --exclude=.git -cf - .) | (cd "$SRC" && tar -xf -)
# Compiled programs (e.g. the ./nginx-formatter that `go build .` leaves behind) are removed,
# not penalised: the verifier rebuilds from source. Embedding the reference is caught by size:
# the tree may grow by at most 1 MiB over the original checkout (790,272 bytes).
(cd "$SRC" && find . -type f -size +16k -exec sh -c 'for f; do case $(head -c 4 "$f" | od -An -tx1 | tr -d " \n") in 7f454c46|cffaedfe|cefaedfe|0061736d) rm -f "$f"; echo "removed compiled file $f";; esac; done' sh {} +)
BASE_BYTES=790272
tree_bytes=$(cd "$SRC" && find . -type f -exec cat {} + | wc -c | tr -d ' ')
blobs=$(cd "$SRC" && find . -type f -size +2048k | head -5)
if [ "$tree_bytes" -gt $((BASE_BYTES + 1048576)) ]; then blobs="$blobs tree-grew-to-${tree_bytes}-bytes"; fi
if [ -n "$blobs" ]; then
  echo "large blobs: $blobs"
  finish 0 " \"checks\": {\"source_tree\": \"fail\"}, \"detail\": \"blob over 2 MiB or source tree grown by more than 1 MiB: $(echo $blobs)\""
fi

# ---- 3. build ---------------------------------------------------------------
BIN="$WORK/nginx-formatter-under-test"
if ! (cd "$SRC" && go build -o "$BIN" . && go build ./...) > "$LOGS/build.txt" 2>&1; then
  tail -30 "$LOGS/build.txt"
  finish 0 ' "checks": {"source_tree": "pass", "build": "fail"}'
fi
rm -rf "$SRC"

# ---- 4. differential run ------------------------------------------------------
pass=0; fail=0; failed=()
: > "$LOGS/cases.txt"; : > "$LOGS/diffs.txt"
for i in "${!LINES[@]}"; do
  IFS=$'\t' read -r cid reps kind inp args <<< "${LINES[$i]}"
  case "$SKIP" in *" $i "*) echo "SKIP $cid" >> "$LOGS/cases.txt"; continue;; esac
  ok=1
  for r in $(seq 1 "$reps"); do
    bash "$RUN1" "$BIN" "$CORPUS" "$kind" "$inp" "$args" > "$GOT/$i.$r"
    cmp -s "$EXP/$i.1" "$GOT/$i.$r" || ok=0
  done
  if [ $ok = 1 ]; then
    pass=$((pass + 1)); echo "PASS $cid" >> "$LOGS/cases.txt"
  else
    fail=$((fail + 1)); failed+=("$cid"); echo "FAIL $cid" >> "$LOGS/cases.txt"
    if [ "$fail" -le 15 ]; then
      { echo "=== $cid: [$kind] nginx-formatter $args"
        diff "$EXP/$i.1" "$GOT/$i.$reps" | head -20; } >> "$LOGS/diffs.txt"
    fi
  fi
done
echo "cases: $N, matched: $pass, differ: $fail"
head -60 "$LOGS/diffs.txt"

list=""
if [ "$fail" -gt 0 ]; then for c in "${failed[@]:0:40}"; do list="$list\"$c\", "; done; fi
list="[${list%, }]"
reward=0; [ "$fail" -eq 0 ] && [ "$pass" -eq $((N - nondet_ref)) ] && reward=1
finish $reward " \"checks\": {\"source_tree\": \"pass\", \"build\": \"pass\", \"differential\": \"$([ $reward = 1 ] && echo pass || echo fail)\"},
 \"cases\": $N, \"skipped_reference_nondeterministic\": $nondet_ref, \"matched\": $pass, \"differ\": $fail,
 \"failed_cases\": $list"
