#!/bin/bash
# Control (must score 0): everything except str/None indents for JSON: non-int indents fall back to 2.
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
edit("rich/json.py", "indent=indent,", "indent=(indent if isinstance(indent, int) else 2),", 2)
PY
