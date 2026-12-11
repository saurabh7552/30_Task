#!/bin/bash
# Control (must score 0): the full upstream change except a624dc9 feat(ast,parser): round-trip ClickHouse SAMPLE and ORDER BY WITH FILL (#534)
# (its non-test Go changes are reverted after applying solution/solve.sh).
set -euo pipefail
cd "${REPO:-/workspace/repo}"
bash "${SOLUTION:-/solution/solve.sh}"
git apply -R --whitespace=nowarn <<'REVERT_PATCH'
diff --git a/pkg/formatter/render.go b/pkg/formatter/render.go
index b413d96..f07e761 100644
--- a/pkg/formatter/render.go
+++ b/pkg/formatter/render.go
@@ -1241,6 +1241,18 @@ func orderBySQL(orders []ast.OrderByExpression) string {
 				s += " NULLS LAST"
 			}
 		}
+		if w := o.WithFill; w != nil {
+			s += " WITH FILL"
+			if w.From != nil {
+				s += " FROM " + exprSQL(w.From)
+			}
+			if w.To != nil {
+				s += " TO " + exprSQL(w.To)
+			}
+			if w.Step != nil {
+				s += " STEP " + exprSQL(w.Step)
+			}
+		}
 		parts[i] = s
 	}
 	return strings.Join(parts, ", ")
diff --git a/pkg/sql/ast/ast_clauses.go b/pkg/sql/ast/ast_clauses.go
index a1ea46c..caaa891 100644
--- a/pkg/sql/ast/ast_clauses.go
+++ b/pkg/sql/ast/ast_clauses.go
@@ -189,15 +189,46 @@ type OrderByExpression struct {
 	Expression Expression // The expression to order by
 	Ascending  bool       // true for ASC (default), false for DESC
 	NullsFirst *bool      // nil = default behavior, true = NULLS FIRST, false = NULLS LAST
+	// WithFill — ClickHouse "WITH FILL FROM x TO y STEP z" modifier.
+	// Fields are nil when the corresponding part is absent.
+	WithFill *WithFillClause
+}
+
+// WithFillClause — ClickHouse "WITH FILL [FROM x] [TO y] [STEP z]".
+type WithFillClause struct {
+	From Expression
+	To   Expression
+	Step Expression
+	Pos  models.Location
+}
+
+func (w *WithFillClause) expressionNode()     {}
+func (w WithFillClause) TokenLiteral() string { return "WITH FILL" }
+func (w WithFillClause) Children() []Node {
+	var out []Node
+	if w.From != nil {
+		out = append(out, w.From)
+	}
+	if w.To != nil {
+		out = append(out, w.To)
+	}
+	if w.Step != nil {
+		out = append(out, w.Step)
+	}
+	return out
 }
 
 func (*OrderByExpression) expressionNode()        {}
 func (o *OrderByExpression) TokenLiteral() string { return "ORDER BY" }
 func (o *OrderByExpression) Children() []Node {
+	var children []Node
 	if o.Expression != nil {
-		return []Node{o.Expression}
+		children = append(children, o.Expression)
 	}
-	return nil
+	if o.WithFill != nil {
+		children = append(children, o.WithFill)
+	}
+	return children
 }
 
 // WindowSpec represents a window specification
diff --git a/pkg/sql/ast/pool_statement_release.go b/pkg/sql/ast/pool_statement_release.go
index a41b7c9..59657c6 100644
--- a/pkg/sql/ast/pool_statement_release.go
+++ b/pkg/sql/ast/pool_statement_release.go
@@ -411,6 +411,12 @@ func PutSelectStatement(stmt *SelectStatement) {
 	for i := range stmt.OrderBy {
 		PutExpression(stmt.OrderBy[i].Expression)
 		stmt.OrderBy[i].Expression = nil
+		if wf := stmt.OrderBy[i].WithFill; wf != nil {
+			PutExpression(wf.From)
+			PutExpression(wf.To)
+			PutExpression(wf.Step)
+			stmt.OrderBy[i].WithFill = nil
+		}
 	}
 	stmt.OrderBy = stmt.OrderBy[:0]
 
diff --git a/pkg/sql/ast/sql.go b/pkg/sql/ast/sql.go
index 4b4e76a..bd3965e 100644
--- a/pkg/sql/ast/sql.go
+++ b/pkg/sql/ast/sql.go
@@ -595,6 +595,11 @@ func (s *SelectStatement) SQL() string {
 		sb.WriteString(strings.Join(elems, ", "))
 	}
 
+	if s.Sample != nil {
+		sb.WriteString(" ")
+		sb.WriteString(s.Sample.SQL())
+	}
+
 	if s.PrewhereClause != nil {
 		sb.WriteString(" PREWHERE ")
 		sb.WriteString(exprSQL(s.PrewhereClause))
@@ -1327,11 +1332,36 @@ func orderBySQL(orders []OrderByExpression) string {
 				s += " NULLS LAST"
 			}
 		}
+		if o.WithFill != nil {
+			s += withFillSQL(o.WithFill)
+		}
 		parts[i] = s
 	}
 	return strings.Join(parts, ", ")
 }
 
+// withFillSQL renders a ClickHouse "WITH FILL [FROM x] [TO y] [STEP z]" modifier.
+func withFillSQL(w *WithFillClause) string {
+	if w == nil {
+		return ""
+	}
+	var b strings.Builder
+	b.WriteString(" WITH FILL")
+	if w.From != nil {
+		b.WriteString(" FROM ")
+		b.WriteString(exprSQL(w.From))
+	}
+	if w.To != nil {
+		b.WriteString(" TO ")
+		b.WriteString(exprSQL(w.To))
+	}
+	if w.Step != nil {
+		b.WriteString(" STEP ")
+		b.WriteString(exprSQL(w.Step))
+	}
+	return b.String()
+}
+
 func tableRefSQL(t *TableReference) string {
 	sb := getBuilder()
 	defer putBuilder(sb)
@@ -1867,3 +1897,28 @@ func (c *ConnectByClause) ToSQL() string {
 	b.WriteString(exprSQL(c.Condition))
 	return b.String()
 }
+
+// SQL renders a ClickHouse SAMPLE clause, e.g. "SAMPLE 0.1" or
+// "SAMPLE 1/10 OFFSET 2/10".
+func (s *SampleClause) SQL() string {
+	if s == nil {
+		return ""
+	}
+	sb := getBuilder()
+	defer putBuilder(sb)
+	sb.WriteString("SAMPLE ")
+	v := s.Value
+	if s.Value != "" && s.Denominator != "" {
+		v = s.Value + "/" + s.Denominator
+	}
+	sb.WriteString(v)
+	if s.Offset != "" {
+		sb.WriteString(" OFFSET ")
+		o := s.Offset
+		if s.OffsetDenominator != "" {
+			o = s.Offset + "/" + s.OffsetDenominator
+		}
+		sb.WriteString(o)
+	}
+	return sb.String()
+}
diff --git a/pkg/sql/parser/select_clauses.go b/pkg/sql/parser/select_clauses.go
index d1b1b2a..0d6cbd8 100644
--- a/pkg/sql/parser/select_clauses.go
+++ b/pkg/sql/parser/select_clauses.go
@@ -563,13 +563,14 @@ func (p *Parser) parseOrderByClause() ([]ast.OrderByExpression, error) {
 
 		// ClickHouse WITH FILL per-entry tail:
 		//   ORDER BY expr [ASC|DESC] WITH FILL [FROM x] [TO y] [STEP z]
-		// Consume permissively; the clause is not modeled on the AST yet.
 		if p.dialect == string(keywords.DialectClickHouse) &&
 			p.isType(models.TokenTypeWith) &&
 			strings.EqualFold(p.peekToken().Token.Value, "FILL") {
-			p.advance() // WITH
-			p.advance() // FILL
-			p.skipClickHouseWithFillTail()
+			fill, err := p.parseClickHouseWithFill()
+			if err != nil {
+				return nil, err
+			}
+			entry.WithFill = fill
 		}
 
 		orderByExprs = append(orderByExprs, entry)
@@ -582,22 +583,39 @@ func (p *Parser) parseOrderByClause() ([]ast.OrderByExpression, error) {
 	return orderByExprs, nil
 }
 
-// skipClickHouseWithFillTail consumes the optional FROM / TO / STEP arguments
-// of a ClickHouse "ORDER BY expr WITH FILL" modifier. Each argument is a
-// single expression (possibly an INTERVAL). The tail ends at the next comma
-// (more ORDER BY items), next clause keyword, ';', or EOF.
-func (p *Parser) skipClickHouseWithFillTail() {
+// parseClickHouseWithFill consumes "WITH FILL [FROM x] [TO y] [STEP z]" and
+// models it into a *ast.WithFillClause so it can round-trip.
+func (p *Parser) parseClickHouseWithFill() (*ast.WithFillClause, error) {
+	pos := p.currentLocation()
+	p.advance() // WITH
+	p.advance() // FILL
+	fill := &ast.WithFillClause{Pos: pos}
 	for {
 		val := strings.ToUpper(p.currentToken.Token.Value)
-		if val != "FROM" && val != "TO" && val != "STEP" {
-			return
-		}
-		p.advance() // FROM / TO / STEP
-		// Consume one expression; ignore parse errors so unusual forms
-		// (INTERVAL '1 day', expressions with function calls, etc.) don't
-		// surface as parser errors for this permissive skip.
-		if _, err := p.parseExpression(); err != nil {
-			return
+		switch val {
+		case "FROM":
+			p.advance()
+			e, err := p.parseExpression()
+			if err != nil {
+				return nil, err
+			}
+			fill.From = e
+		case "TO":
+			p.advance()
+			e, err := p.parseExpression()
+			if err != nil {
+				return nil, err
+			}
+			fill.To = e
+		case "STEP":
+			p.advance()
+			e, err := p.parseExpression()
+			if err != nil {
+				return nil, err
+			}
+			fill.Step = e
+		default:
+			return fill, nil
 		}
 	}
 }
REVERT_PATCH
