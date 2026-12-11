#!/bin/bash
# Differential check of the port against the reference CLI.
# usage: ./compare.sh [CASE_DIR]   (default: ./examples)
# A case is NAME.skill or NAME.skill.md, optionally with NAME.options.json.
HERE=$(cd "$(dirname "$0")" && pwd)
DIR=${1:-$HERE/examples}
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
pass=0; fail=0
for f in "$DIR"/*; do
  case "$f" in *.options.json|*.expected.json|*.expected.exit) continue;; esac
  base=$(basename "$f"); stem=${base%%.*}
  args=(); [ -f "$DIR/$stem.options.json" ] && args=(--options "$DIR/$stem.options.json")
  skillcheck-ref "${args[@]}" "$f" > "$TMP/ref.out" 2>/dev/null; ee=$?
  python3 "$HERE/skillcheck.py" "${args[@]}" "$f" > "$TMP/port.out" 2>/dev/null; ge=$?
  if cmp -s "$TMP/ref.out" "$TMP/port.out" && [ $ee == $ge ]; then pass=$((pass+1)); else fail=$((fail+1)); echo "MISMATCH $base (exit ref=$ee port=$ge)"; fi
done
echo "pass=$pass fail=$fail"
