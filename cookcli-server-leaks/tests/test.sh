#!/bin/bash
# Verifier for cookcli-server-leaks.
#
# 1. restores the hidden integration tests over the repo's tests/ directory;
# 2. builds `cook` (offline);
# 3. drives `cook server` black-box over HTTP (tests/verify.py);
# 4. runs the upstream integration tests that cover the reported behaviour,
#    plus the existing server suites as regressions.
# reward = 1 only if every step passes.
#
# Locally: COOKCLI_REPO=/path/to/repo VERIFIER_LOG_DIR=/tmp/logs bash tests/test.sh
set -uo pipefail

TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="${COOKCLI_REPO:-/workspace}"
LOGS="${VERIFIER_LOG_DIR:-/logs/verifier}"
mkdir -p "$LOGS"
echo 0 > "$LOGS/reward.txt"

export CARGO_TERM_COLOR=never
export CARGO_NET_OFFLINE=true
export RUST_BACKTRACE=0
PY="$(command -v python3 || command -v python)"

finish() {
  # $1 = build ok (true/false); blackbox json; cargo json
  "$PY" - "$LOGS" "$1" <<'PYEOF'
import json, os, sys
logs, build_ok = sys.argv[1], sys.argv[2] == "true"
res = {"build": {"passed": build_ok}}
for name in ("blackbox.json", "cargo_tests.json"):
    p = os.path.join(logs, name)
    if os.path.exists(p):
        try:
            res.update(json.load(open(p)))
        except Exception as e:
            res[name] = {"passed": False, "detail": repr(e)}
    elif build_ok:
        res[name] = {"passed": False, "detail": "missing"}
ok = all(v.get("passed") for v in res.values())
json.dump({"reward": 1 if ok else 0, "checks": res}, open(os.path.join(logs, "results.json"), "w"), indent=2)
open(os.path.join(logs, "reward.txt"), "w").write("1\n" if ok else "0\n")
print("REWARD", 1 if ok else 0)
for k, v in res.items():
    print(("PASS " if v.get("passed") else "FAIL ") + k)
PYEOF
}

cd "$REPO" || { finish false; exit 0; }
rm -f "$LOGS/blackbox.json" "$LOGS/cargo_tests.json"

# --- 1. hidden tests (ignore whatever the agent wrote under these names) ---
rm -rf tests/common tests/fixtures tests/snapshots
# -m: give the restored files a fresh time stamp, so cargo rebuilds every test binary from them
tar -xzmf "$TESTS_DIR/hidden_tests.tar.gz" -C "$REPO"

# Compiled front-end assets are gitignored and only embedded; any content works.
mkdir -p static/css static/js
[ -f static/css/output.css ] || : > static/css/output.css
[ -f static/js/editor.bundle.js ] || : > static/js/editor.bundle.js

# --- 2. build ---
if ! timeout 1500 cargo build --offline --bin cook > "$LOGS/build.log" 2>&1; then
  tail -n 60 "$LOGS/build.log"
  finish false
  exit 0
fi
COOK="$REPO/target/debug/cook"

# --- 3. black-box HTTP checks ---
timeout 900 "$PY" "$TESTS_DIR/verify.py" "$COOK" "$LOGS/blackbox.json" 2>&1 | tee "$LOGS/blackbox.log"

# --- 4. upstream integration tests ---
TARGETS=(
  recipe_tree_paths_test shopping_list_remove_test server_auth_test recipe_image_api_test
  aisles_api_test server_paths_test
  shopping_list_test pantry_test path_traversal_test shopping_list_path_traversal_test
  shopping_list_titles_test recipe_file_api_test menu_api_test recipe_api_tags_test
)
: > "$LOGS/cargo_tests.log"
CARGO_RESULTS="{"
first=1
for t in "${TARGETS[@]}"; do
  if timeout 900 cargo test --offline --test "$t" -- --test-threads=4 >> "$LOGS/cargo_tests.log" 2>&1; then
    ok=true
  else
    ok=false
    echo "cargo test --test $t FAILED"
  fi
  [ $first -eq 1 ] || CARGO_RESULTS+=","
  first=0
  CARGO_RESULTS+="\"cargo:$t\": {\"passed\": $ok}"
done
CARGO_RESULTS+="}"
echo "$CARGO_RESULTS" > "$LOGS/cargo_tests.json"
grep -E '^test .*FAILED|panicked at' "$LOGS/cargo_tests.log" | head -n 40

finish true
exit 0
