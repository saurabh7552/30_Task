#!/bin/bash
# Control (must score 0): everything except the forced header=bottom / footer=top vertical alignment in tables.
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
export REPO=${REPO:-/workspace/repo}
bash "$HERE/../solution/solve.sh"
cd "$REPO"
python3 - <<'PY'
import re
def edit(path, old, new, count=1):
    s = open(path, encoding="utf-8").read()
    assert old in s, (path, old)
    s = s.replace(old, new, count)
    open(path, "w", encoding="utf-8").write(s)
edit("rich/table.py", "if header_row:\n                    vertical = \"bottom\"\n                elif footer_row:\n                    vertical = \"top\"", "if False:\n                    pass")
PY
