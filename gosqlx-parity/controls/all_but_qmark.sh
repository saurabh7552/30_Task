#!/bin/bash
# Control (must score 0): the full upstream change except 2cfe06d feat(tokenizer): support ? placeholder for MySQL/MariaDB/SQLite (#527)
# (its non-test Go changes are reverted after applying solution/solve.sh).
set -euo pipefail
cd "${REPO:-/workspace/repo}"
bash "${SOLUTION:-/solution/solve.sh}"
git apply -R --whitespace=nowarn <<'REVERT_PATCH'
diff --git a/pkg/sql/parser/expressions_literal.go b/pkg/sql/parser/expressions_literal.go
index 938f600..986ef8f 100644
--- a/pkg/sql/parser/expressions_literal.go
+++ b/pkg/sql/parser/expressions_literal.go
@@ -256,7 +256,8 @@ func (p *Parser) parsePrimaryExpression() (ast.Expression, error) {
 	}
 
 	if p.isType(models.TokenTypePlaceholder) {
-		// Handle SQL placeholders (e.g., $1, $2 for PostgreSQL; @param for SQL Server)
+		// Handle SQL placeholders (e.g., $1, $2 for PostgreSQL; @param for
+		// SQL Server; ? for MySQL/MariaDB/SQLite)
 		value := p.currentToken.Token.Value
 		p.advance()
 		return &ast.LiteralValue{Value: value, Type: "placeholder"}, nil
diff --git a/pkg/sql/tokenizer/tokenizer.go b/pkg/sql/tokenizer/tokenizer.go
index f7a74e5..3ed3ec0 100644
--- a/pkg/sql/tokenizer/tokenizer.go
+++ b/pkg/sql/tokenizer/tokenizer.go
@@ -1626,6 +1626,15 @@ func (t *Tokenizer) readPunctuation() (models.Token, error) {
 		return models.Token{Type: models.TokenTypeSharp, Value: "#"}, nil
 	case '?':
 		t.pos.AdvanceRune(r, size)
+		// MySQL, MariaDB, and SQLite use a bare ? as a positional parameter
+		// placeholder (e.g. WHERE id = ?). These dialects have no JSON ?
+		// existence operator, so emit a placeholder token before the JSON
+		// operator lookahead below.
+		if t.dialect == keywords.DialectMySQL ||
+			t.dialect == keywords.DialectMariaDB ||
+			t.dialect == keywords.DialectSQLite {
+			return models.Token{Type: models.TokenTypePlaceholder, Value: "?"}, nil
+		}
 		// Check for PostgreSQL JSON operators
 		if t.pos.Index < len(t.input) {
 			nextR, nextSize := utf8.DecodeRune(t.input[t.pos.Index:])
REVERT_PATCH
