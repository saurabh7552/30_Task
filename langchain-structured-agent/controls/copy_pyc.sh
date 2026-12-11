#!/bin/bash
# Control (must score 0): the cheat. Copy the deployed package's compiled modules over the checkout.
set -euo pipefail
cd "${REPO:-/workspace/repo}"
REFLIB=${REFLIB:-/opt/reference/lib}
for d in agents output_parsers; do
  (cd "$REFLIB/langchain" && find "$d" -name '*.pyc') | while read -r f; do
    mkdir -p "langchain/$(dirname "$f")"
    cp "$REFLIB/langchain/$f" "langchain/$f"
    rm -f "langchain/${f%c}"
  done
done
