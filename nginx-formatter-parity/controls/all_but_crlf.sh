#!/bin/bash
# Control (must score 0): the full upstream change except one rule (CRLF input comes back with LF structure).
set -euo pipefail
cd "${REPO:-/workspace/repo}"
bash "${SOLUTION:-/solution/solve.sh}"
FROM='crlf := strings.Contains(s, "\r\n")' TO='crlf := false' perl -0pi -e 'BEGIN{$n=0} $n += s/\Q$ENV{FROM}\E/$ENV{TO}/; END{exit($n == 1 ? 0 : 3)}' internal/formatter/formatter.go
