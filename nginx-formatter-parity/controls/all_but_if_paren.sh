#!/bin/bash
# Control (must score 0): the full upstream change except one rule (stray space before the closing parenthesis of if kept).
set -euo pipefail
cd "${REPO:-/workspace/repo}"
bash "${SOLUTION:-/solution/solve.sh}"
FROM='if name == "if" && len(args) > 1' TO='if false && name == "if" && len(args) > 1' perl -0pi -e 'BEGIN{$n=0} $n += s/\Q$ENV{FROM}\E/$ENV{TO}/; END{exit($n == 1 ? 0 : 3)}' internal/nginx/printer.go
