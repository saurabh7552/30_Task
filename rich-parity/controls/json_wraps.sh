#!/bin/bash
# Control (must score 0): everything except print_json's soft_wrap: long JSON lines are wrapped/cropped again.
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
edit("rich/console.py", "self.print(json_renderable, soft_wrap=True)", "self.print(json_renderable)")
PY
