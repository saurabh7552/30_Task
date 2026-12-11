#!/bin/bash
# Control (must score 0): the full upstream change except one rule (no nesting limit).
set -euo pipefail
cd "${REPO:-/workspace/repo}"
bash "${SOLUTION:-/solution/solve.sh}"
FROM='const MaxBlockDepth = 64' TO='const MaxBlockDepth = 1 << 30' perl -0pi -e 'BEGIN{$n=0} $n += s/\Q$ENV{FROM}\E/$ENV{TO}/; END{exit($n == 1 ? 0 : 3)}' internal/nginx/parser.go
