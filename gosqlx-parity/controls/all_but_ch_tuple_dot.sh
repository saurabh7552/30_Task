#!/bin/bash
# Control (must score 0): the full upstream change except 274d4b9 feat(parser): ClickHouse array/tuple element access via dot (d.1) (#535)
# (its non-test Go changes are reverted after applying solution/solve.sh).
set -euo pipefail
cd "${REPO:-/workspace/repo}"
bash "${SOLUTION:-/solution/solve.sh}"
git apply -R --whitespace=nowarn <<'REVERT_PATCH'
diff --git a/pkg/sql/parser/expressions_literal.go b/pkg/sql/parser/expressions_literal.go
index 0451610..938f600 100644
--- a/pkg/sql/parser/expressions_literal.go
+++ b/pkg/sql/parser/expressions_literal.go
@@ -194,10 +194,11 @@ func (p *Parser) parsePrimaryExpression() (ast.Expression, error) {
 					Pos:   identPos,
 				}
 				p.advance()
-			} else if p.isIdentifier() || p.isNonReservedKeyword() {
+			} else if p.isIdentifier() || p.isNonReservedKeyword() || (p.dialect == string(keywords.DialectClickHouse) && p.isNumericLiteral()) {
 				// Handle table.column (qualified identifier).
 				// isNonReservedKeyword covers reserved words valid as column
 				// names after a dot, e.g. table.KEY, schema.INDEX, alias.VIEW.
+				// ClickHouse also allows numeric element access: d.1, tuple.2.
 				ident = &ast.Identifier{
 					Table: ident.Name,
 					Name:  p.currentToken.Token.Value,
REVERT_PATCH
