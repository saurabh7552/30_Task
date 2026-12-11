#!/bin/bash
# Control (must score 0): everything except max_depth on dataclasses, attrs and rich_repr objects (only containers are cut).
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
s = open("rich/pretty.py", encoding="utf-8").read()
parts = s.split("if reached_max_depth:")
assert len(parts) == 5
s = parts[0] + "if False:" + parts[1] + "if False:" + parts[2] + "if False:" + parts[3] + "if reached_max_depth:" + parts[4]
open("rich/pretty.py", "w", encoding="utf-8").write(s)
PY
