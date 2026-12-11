#!/bin/bash
# Verifier entry point for rich-parity. All logic is in verify.py (see its docstring).
#   Local: REPO=<tree> TESTS=<tests dir> LOGS=<dir> REFLIB=<ref lib dir> KEEP_REF=1 bash tests/test.sh
TESTS=${TESTS:-$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)}
export TESTS
LOGS=${LOGS:-/logs/verifier}
mkdir -p "$LOGS"
echo 0 > "$LOGS/reward.txt"
python3 "$TESTS/verify.py" || { echo 0 > "$LOGS/reward.txt"; echo "verifier crashed"; }
exit 0
