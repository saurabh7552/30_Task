#!/bin/bash
# Control (must score 0): the full upstream change except one rule (old word splitting on } # and quotes:
# isIdentBreak also stops a bare word at "}", "#", '"' and "'").
set -euo pipefail
cd "${REPO:-/workspace/repo}"
bash "${SOLUTION:-/solution/solve.sh}"
cat > /tmp/ident_break.pl <<'PERL'
BEGIN { $n = 0 }
$n += s/(func isIdentBreak\(c rune\) bool \{\n\treturn c == 0 \|\| isSpace\(c\) \|\| c == ';' \|\| c == '\{')\n/$1 || c == '}' || c == '#' || c == '"' || c == '\\''\n/;
END { exit($n == 1 ? 0 : 3) }
PERL
perl -0pi /tmp/ident_break.pl internal/nginx/lexer.go
