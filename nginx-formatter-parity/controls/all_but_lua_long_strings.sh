#!/bin/bash
# Control (must score 0): the full upstream change except one rule (Lua long brackets re-indented like any other raw line).
set -euo pipefail
cd "${REPO:-/workspace/repo}"
bash "${SOLUTION:-/solution/solve.sh}"
FROM='inside := longStringLines(strings.Join(src, "\n"))' TO='inside := make([]bool, len(src))' perl -0pi -e 'BEGIN{$n=0} $n += s/\Q$ENV{FROM}\E/$ENV{TO}/; END{exit($n == 1 ? 0 : 3)}' internal/nginx/printer.go
