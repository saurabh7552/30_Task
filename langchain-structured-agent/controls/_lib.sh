#!/bin/bash
# Helpers for the controls (sourced). The reference patch lives inside solution/solve.sh.
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
export REPO=${REPO:-/workspace/repo}

oracle_patch() {
  sed -n "/^git apply.*<<'ORACLE_PATCH'/,/^ORACLE_PATCH\$/p" "$HERE/../solution/solve.sh" | sed '1d;$d'
}

# apply only some files of the reference patch: apply_part --include=<glob> ...
apply_part() {
  cd "$REPO"
  oracle_patch | git apply --whitespace=nowarn "$@"
}

apply_all() {
  bash "$HERE/../solution/solve.sh"
}

# edit FILE OLD NEW : exact, must match once
edit() {
  python3 - "$@" <<'PY'
import sys
path, old, new = sys.argv[1:4]
s = open(path, encoding="utf-8").read()
assert s.count(old) >= 1, (path, old)
open(path, "w", encoding="utf-8").write(s.replace(old, new, 1))
PY
}
