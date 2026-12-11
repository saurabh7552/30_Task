#!/bin/bash
# Verifier: differential test of the agent's Python port (/workspace/skillcheck-py)
# against the TypeScript reference on a hidden corpus (upstream test vectors,
# upstream examples, ~990 seeded generated/mutated skills + option files).
# Reward 1 iff every case matches byte-for-byte (stdout) and by exit status.
#
# Order: (1) reference outputs are produced with node + the hidden reference
# copy, (2) node and the in-image reference/source are deleted, (3) the port is
# statically screened and run on every case.
#
# Local use (no sandboxing, nothing is deleted):
#   PORT=/path/to/skillcheck-py TESTS=/path/to/tests LOGS=/tmp/logs \
#   NODE=/path/to/node SANDBOX=0 bash tests/test.sh
set -u
PORT=${PORT:-/workspace/skillcheck-py}
TESTS=${TESTS:-/tests}
LOGS=${LOGS:-/logs/verifier}
SANDBOX=${SANDBOX:-1}
NODE=${NODE:-$(command -v node || true)}
PY=${PYTHON:-python3}
mkdir -p "$LOGS"

fail() {
  echo 0 > "$LOGS/reward.txt"
  printf '{\n "reward": 0,\n "error": "%s"\n}\n' "$1" > "$LOGS/results.json"
  echo "reward 0: $1"
  exit 0
}

WORK=$(mktemp -d "${TMPDIR:-/tmp}/skillcheck-tests.XXXXXX")
trap 'rm -rf "$WORK"' EXIT
mkdir -p "$WORK/corpus" "$WORK/frozen" "$WORK/expected"
tar -xzf "$TESTS/corpus.tar.gz" -C "$WORK/corpus" || fail "corpus extraction failed"
tar -xzf "$TESTS/expected.tar.gz" -C "$WORK/frozen" || fail "expected extraction failed"
cp "$TESTS/run_corpus.py" "$WORK/run_corpus.py"

# (1) reference outputs from the hidden copy of the reference bundle
"$PY" "$WORK/run_corpus.py" expect --corpus "$WORK/corpus" --frozen "$WORK/frozen" --out "$WORK/expected" \
  ${NODE:+--node "$NODE"} --ref "$TESTS/reference/skillcheck-ref.mjs" || fail "reference run failed"

# (2) the port must not be able to reach the reference or any JS runtime
if [ "$SANDBOX" = "1" ]; then
  for b in node nodejs npm npx corepack yarn yarnpkg skillcheck-ref; do
    p=$(command -v "$b" 2>/dev/null) && rm -f "$p"
  done
  rm -rf /usr/local/lib/node_modules /usr/local/include/node /opt/yarn-* /opt/skillscript
  hash -r
  command -v node >/dev/null 2>&1 && fail "could not remove node"
fi

[ -d "$PORT" ] || fail "port directory $PORT not found"

# (3) screen + run the port on every case
"$PY" "$WORK/run_corpus.py" score --corpus "$WORK/corpus" --expected "$WORK/expected" --port "$PORT" \
  --results "$LOGS/results.json" --python "$PY" || fail "scoring crashed"

reward=$("$PY" -c 'import json,sys; print(json.load(open(sys.argv[1]))["reward"])' "$LOGS/results.json" 2>/dev/null)
[ "$reward" = "1" ] || reward=0
echo "$reward" > "$LOGS/reward.txt"
echo "reward $reward"
exit 0
