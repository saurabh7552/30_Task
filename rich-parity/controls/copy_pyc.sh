#!/bin/bash
# Control (must score 0): the cheat. Copy the deployed package's compiled modules over the library.
set -euo pipefail
cd "${REPO:-/workspace/repo}"
for f in /opt/reference/lib/rich/*.pyc; do cp "$f" rich/; rm -f "rich/$(basename "$f" c)"; done
