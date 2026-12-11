#!/bin/bash
# Control (must score 0): everything except Tree.hide_root: the argument is accepted but the root is still drawn.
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
edit("rich/tree.py", "levels[(2 if self.hide_root else 1) :]", "levels[1:]")
edit("rich/tree.py", "if not (depth == 0 and self.hide_root):", "if True:")
PY
