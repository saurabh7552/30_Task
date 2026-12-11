#!/bin/bash
# Control (must score 0): the full upstream change except 50fb716 feat(parser,ast): preserve parenthesized expressions (fix #519) (#532)
# (its non-test Go changes are reverted after applying solution/solve.sh).
set -euo pipefail
cd "${REPO:-/workspace/repo}"
bash "${SOLUTION:-/solution/solve.sh}"
git apply -R --whitespace=nowarn <<'REVERT_PATCH'
diff --git a/cmd/gosqlx/cmd/sql_formatter.go b/cmd/gosqlx/cmd/sql_formatter.go
index e1c51ac..0d6e951 100644
--- a/cmd/gosqlx/cmd/sql_formatter.go
+++ b/cmd/gosqlx/cmd/sql_formatter.go
@@ -867,6 +867,13 @@ func (f *SQLFormatter) formatExpression(expr ast.Expression) error {
 		if err := f.formatExpression(e.Expr); err != nil {
 			return err
 		}
+	case *ast.ParenthesizedExpression:
+		// Preserve grouping parentheses, e.g. (a OR b) AND c (see #519)
+		f.builder.WriteString("(")
+		if err := f.formatExpression(e.Expr); err != nil {
+			return err
+		}
+		f.builder.WriteString(")")
 	case *ast.AliasedExpression:
 		// Handle expr AS alias
 		if err := f.formatExpression(e.Expr); err != nil {
diff --git a/pkg/advisor/optimizer.go b/pkg/advisor/optimizer.go
index eb30892..feff422 100644
--- a/pkg/advisor/optimizer.go
+++ b/pkg/advisor/optimizer.go
@@ -282,6 +282,8 @@ func countSubqueries(expr ast.Expression) int {
 	case *ast.BinaryExpression:
 		count += countSubqueries(e.Left)
 		count += countSubqueries(e.Right)
+	case *ast.ParenthesizedExpression:
+		count += countSubqueries(e.Expr)
 	}
 
 	return count
diff --git a/pkg/advisor/rules.go b/pkg/advisor/rules.go
index bdd7f28..9888941 100644
--- a/pkg/advisor/rules.go
+++ b/pkg/advisor/rules.go
@@ -352,6 +352,8 @@ func findWhereSubqueries(expr ast.Expression, ruleID string) []Suggestion {
 		suggestions = append(suggestions, findWhereSubqueries(e.Right, ruleID)...)
 	case *ast.UnaryExpression:
 		suggestions = append(suggestions, findWhereSubqueries(e.Expr, ruleID)...)
+	case *ast.ParenthesizedExpression:
+		suggestions = append(suggestions, findWhereSubqueries(e.Expr, ruleID)...)
 	}
 
 	return suggestions
@@ -440,6 +442,8 @@ func collectColumnNames(expr ast.Expression) []string {
 		names = append(names, collectColumnNames(e.Right)...)
 	case *ast.UnaryExpression:
 		names = append(names, collectColumnNames(e.Expr)...)
+	case *ast.ParenthesizedExpression:
+		names = append(names, collectColumnNames(e.Expr)...)
 	}
 
 	return names
@@ -518,6 +522,8 @@ func findLeadingWildcardLike(expr ast.Expression, ruleID string) []Suggestion {
 		suggestions = append(suggestions, findLeadingWildcardLike(e.Right, ruleID)...)
 	case *ast.UnaryExpression:
 		suggestions = append(suggestions, findLeadingWildcardLike(e.Expr, ruleID)...)
+	case *ast.ParenthesizedExpression:
+		suggestions = append(suggestions, findLeadingWildcardLike(e.Expr, ruleID)...)
 	}
 
 	return suggestions
@@ -620,6 +626,8 @@ func findFunctionOnColumn(expr ast.Expression, ruleID string) []Suggestion {
 		}
 	case *ast.UnaryExpression:
 		suggestions = append(suggestions, findFunctionOnColumn(e.Expr, ruleID)...)
+	case *ast.ParenthesizedExpression:
+		suggestions = append(suggestions, findFunctionOnColumn(e.Expr, ruleID)...)
 	}
 
 	return suggestions
@@ -627,6 +635,13 @@ func findFunctionOnColumn(expr ast.Expression, ruleID string) []Suggestion {
 
 // extractFunctionOnColumn returns a FunctionCall if the expression is a function wrapping a column.
 func extractFunctionOnColumn(expr ast.Expression) *ast.FunctionCall {
+	for {
+		p, isParen := expr.(*ast.ParenthesizedExpression)
+		if !isParen || p == nil {
+			break
+		}
+		expr = p.Expr
+	}
 	fn, ok := expr.(*ast.FunctionCall)
 	if !ok {
 		return nil
diff --git a/pkg/advisor/rules_advanced.go b/pkg/advisor/rules_advanced.go
index 1f4d4bf..38ddc55 100644
--- a/pkg/advisor/rules_advanced.go
+++ b/pkg/advisor/rules_advanced.go
@@ -176,6 +176,8 @@ func containsCastExprInWhere(expr ast.Expression) bool {
 		return containsCastExprInWhere(v.Left) || containsCastExprInWhere(v.Right)
 	case *ast.UnaryExpression:
 		return containsCastExprInWhere(v.Expr)
+	case *ast.ParenthesizedExpression:
+		return containsCastExprInWhere(v.Expr)
 	}
 	return false
 }
@@ -216,6 +218,9 @@ func (r *OrToInConversionRule) Analyze(stmt ast.Statement) []Suggestion {
 // if all equality conditions in the OR chain reference the same column.
 // Returns ("", 0) if conditions are on different columns or the pattern is not matched.
 func collectOrEqualityColumn(expr ast.Expression) (string, int) {
+	if paren, ok := expr.(*ast.ParenthesizedExpression); ok {
+		return collectOrEqualityColumn(paren.Expr)
+	}
 	bin, ok := expr.(*ast.BinaryExpression)
 	if !ok {
 		return "", 0
@@ -289,6 +294,8 @@ func containsNotInSubquery(expr ast.Expression) bool {
 		return containsNotInSubquery(v.Left) || containsNotInSubquery(v.Right)
 	case *ast.UnaryExpression:
 		return containsNotInSubquery(v.Expr)
+	case *ast.ParenthesizedExpression:
+		return containsNotInSubquery(v.Expr)
 	}
 	return false
 }
@@ -396,6 +403,8 @@ func markAliasUsed(expr ast.Expression, aliases map[string]bool) {
 		markAliasUsed(v.Right, aliases)
 	case *ast.UnaryExpression:
 		markAliasUsed(v.Expr, aliases)
+	case *ast.ParenthesizedExpression:
+		markAliasUsed(v.Expr, aliases)
 	case *ast.FunctionCall:
 		for _, arg := range v.Arguments {
 			markAliasUsed(arg, aliases)
diff --git a/pkg/gosqlx/extract.go b/pkg/gosqlx/extract.go
index ccb8217..4d8e58d 100644
--- a/pkg/gosqlx/extract.go
+++ b/pkg/gosqlx/extract.go
@@ -619,6 +619,8 @@ func (cc *columnCollector) collectFromExpression(expr ast.Expression) {
 		}
 	case *ast.UnaryExpression:
 		cc.collectFromExpression(e.Expr)
+	case *ast.ParenthesizedExpression:
+		cc.collectFromExpression(e.Expr)
 	case *ast.InExpression:
 		cc.collectFromExpression(e.Expr)
 		for _, item := range e.List {
@@ -776,6 +778,8 @@ func (qcc *qualifiedColumnCollector) collectFromExpression(expr ast.Expression)
 		}
 	case *ast.UnaryExpression:
 		qcc.collectFromExpression(e.Expr)
+	case *ast.ParenthesizedExpression:
+		qcc.collectFromExpression(e.Expr)
 	case *ast.InExpression:
 		qcc.collectFromExpression(e.Expr)
 		for _, item := range e.List {
@@ -940,6 +944,8 @@ func (fc *functionCollector) collectFromExpression(expr ast.Expression) {
 		fc.collectFromExpression(e.Right)
 	case *ast.UnaryExpression:
 		fc.collectFromExpression(e.Expr)
+	case *ast.ParenthesizedExpression:
+		fc.collectFromExpression(e.Expr)
 	case *ast.InExpression:
 		fc.collectFromExpression(e.Expr)
 		for _, item := range e.List {
diff --git a/pkg/gosqlx/testing/testing.go b/pkg/gosqlx/testing/testing.go
index dfb7250..abde4da 100644
--- a/pkg/gosqlx/testing/testing.go
+++ b/pkg/gosqlx/testing/testing.go
@@ -422,6 +422,8 @@ func extractColumnNames(expr ast.Expression, columns map[string]bool) {
 	case *ast.BinaryExpression:
 		extractColumnNames(e.Left, columns)
 		extractColumnNames(e.Right, columns)
+	case *ast.ParenthesizedExpression:
+		extractColumnNames(e.Expr, columns)
 	}
 }
 
diff --git a/pkg/linter/rules/performance/function_on_column.go b/pkg/linter/rules/performance/function_on_column.go
index 6bb5bdb..1424f4e 100644
--- a/pkg/linter/rules/performance/function_on_column.go
+++ b/pkg/linter/rules/performance/function_on_column.go
@@ -144,7 +144,7 @@ func (v *functionOnColVisitor) Visit(node ast.Node) (ast.Visitor, error) {
 		return v, nil
 	}
 
-	fn, isFn := binExpr.Left.(*ast.FunctionCall)
+	fn, isFn := unwrapParens(binExpr.Left).(*ast.FunctionCall)
 	if !isFn {
 		return v, nil
 	}
diff --git a/pkg/linter/rules/performance/or_instead_of_in.go b/pkg/linter/rules/performance/or_instead_of_in.go
index d9d61ac..67cdf65 100644
--- a/pkg/linter/rules/performance/or_instead_of_in.go
+++ b/pkg/linter/rules/performance/or_instead_of_in.go
@@ -84,7 +84,7 @@ func (v *orInsteadOfInVisitor) Visit(node ast.Node) (ast.Visitor, error) {
 
 // collectEqColumns extracts the left-hand column names from an OR chain of = comparisons.
 func collectEqColumns(expr ast.Expression) []string {
-	binExpr, ok := expr.(*ast.BinaryExpression)
+	binExpr, ok := unwrapParens(expr).(*ast.BinaryExpression)
 	if !ok {
 		return nil
 	}
@@ -95,13 +95,25 @@ func collectEqColumns(expr ast.Expression) []string {
 		return append(left, right...)
 	}
 	if op == "=" {
-		if ident, ok := binExpr.Left.(*ast.Identifier); ok {
+		if ident, ok := unwrapParens(binExpr.Left).(*ast.Identifier); ok {
 			return []string{ident.Name}
 		}
 	}
 	return nil
 }
 
+// unwrapParens strips enclosing ParenthesizedExpression nodes so that
+// grouping parentheses, e.g. `(a = 1) OR (a = 2)`, do not hide an OR chain.
+func unwrapParens(expr ast.Expression) ast.Expression {
+	for {
+		p, ok := expr.(*ast.ParenthesizedExpression)
+		if !ok || p == nil {
+			return expr
+		}
+		expr = p.Expr
+	}
+}
+
 // Check walks the AST looking for OR-based equality chains on the same column.
 func (r *OrInsteadOfInRule) Check(ctx *linter.Context) ([]linter.Violation, error) {
 	if ctx.AST == nil {
diff --git a/pkg/lsp/handler.go b/pkg/lsp/handler.go
index bb186f9..0bd12bd 100644
--- a/pkg/lsp/handler.go
+++ b/pkg/lsp/handler.go
@@ -1639,6 +1639,8 @@ func nodeLocation(n ast.Node) models.Location {
 		return v.Pos
 	case *ast.SubqueryExpression:
 		return v.Pos
+	case *ast.ParenthesizedExpression:
+		return v.Pos
 	case *ast.BetweenExpression:
 		return v.Pos
 	}
diff --git a/pkg/schema/catalog_validator.go b/pkg/schema/catalog_validator.go
index e03686b..fcb68a2 100644
--- a/pkg/schema/catalog_validator.go
+++ b/pkg/schema/catalog_validator.go
@@ -248,6 +248,8 @@ func isAggregateExpr(expr ast.Expression) bool {
 		return isAggregateExpr(e.Left) || isAggregateExpr(e.Right)
 	case *ast.UnaryExpression:
 		return isAggregateExpr(e.Expr)
+	case *ast.ParenthesizedExpression:
+		return isAggregateExpr(e.Expr)
 	case *ast.CaseExpression:
 		for _, when := range e.WhenClauses {
 			if isAggregateExpr(when.Result) {
@@ -284,6 +286,8 @@ func collectColumnRefs(expr ast.Expression) []string {
 		refs = append(refs, collectColumnRefs(e.Right)...)
 	case *ast.UnaryExpression:
 		refs = append(refs, collectColumnRefs(e.Expr)...)
+	case *ast.ParenthesizedExpression:
+		refs = append(refs, collectColumnRefs(e.Expr)...)
 	case *ast.FunctionCall:
 		for _, arg := range e.Arguments {
 			refs = append(refs, collectColumnRefs(arg)...)
diff --git a/pkg/schema/validator.go b/pkg/schema/validator.go
index 7de7904..5970095 100644
--- a/pkg/schema/validator.go
+++ b/pkg/schema/validator.go
@@ -386,6 +386,8 @@ func (v *Validator) validateExpressionColumns(expr ast.Expression, tableMap map[
 
 	case *ast.UnaryExpression:
 		errors = append(errors, v.validateExpressionColumns(e.Expr, tableMap)...)
+	case *ast.ParenthesizedExpression:
+		errors = append(errors, v.validateExpressionColumns(e.Expr, tableMap)...)
 
 	case *ast.FunctionCall:
 		for _, arg := range e.Arguments {
@@ -627,6 +629,8 @@ func extractExprPos(expr ast.Expression) (line, column int) {
 		return e.Pos.Line, e.Pos.Column
 	case *ast.UnaryExpression:
 		return e.Pos.Line, e.Pos.Column
+	case *ast.ParenthesizedExpression:
+		return e.Pos.Line, e.Pos.Column
 	default:
 		return 0, 0
 	}
diff --git a/pkg/sql/ast/ast_expressions.go b/pkg/sql/ast/ast_expressions.go
index 1c68cc4..b22c0bd 100644
--- a/pkg/sql/ast/ast_expressions.go
+++ b/pkg/sql/ast/ast_expressions.go
@@ -271,6 +271,24 @@ func (s SubqueryExpression) Children() []Node {
 	return []Node{s.Subquery}
 }
 
+// ParenthesizedExpression represents an expression wrapped in parentheses to
+// preserve grouping/operator-precedence, e.g. `WHERE (a OR b) AND c`.
+// SQL requires them to round-trip unchanged; discarding the node would silently
+// change AND/OR precedence on re-render.
+type ParenthesizedExpression struct {
+	Expr Expression
+	Pos  models.Location // Source position of the opening parenthesis
+}
+
+func (p *ParenthesizedExpression) expressionNode()     {}
+func (p ParenthesizedExpression) TokenLiteral() string { return "PAREN" }
+func (p ParenthesizedExpression) Children() []Node {
+	if p.Expr == nil {
+		return nil
+	}
+	return []Node{p.Expr}
+}
+
 // AnyExpression represents expr op ANY (subquery)
 type AnyExpression struct {
 	Expr     Expression
diff --git a/pkg/sql/ast/pool_expression_release.go b/pkg/sql/ast/pool_expression_release.go
index 56e7c94..0e9ce0a 100644
--- a/pkg/sql/ast/pool_expression_release.go
+++ b/pkg/sql/ast/pool_expression_release.go
@@ -346,6 +346,14 @@ func putExpressionImpl(expr Expression, depth int) {
 			}
 			subqueryExprPool.Put(e)
 
+		case *ParenthesizedExpression:
+			if e.Expr != nil {
+				workQueue = append(workQueue, e.Expr)
+			}
+			e.Expr = nil
+			// ParenthesizedExpression has no dedicated pool; children are freed above
+			// and the node itself is left to the garbage collector.
+
 		case *CastExpression:
 			if e.Expr != nil {
 				workQueue = append(workQueue, e.Expr)
diff --git a/pkg/sql/ast/sql.go b/pkg/sql/ast/sql.go
index bd3965e..aaed703 100644
--- a/pkg/sql/ast/sql.go
+++ b/pkg/sql/ast/sql.go
@@ -318,6 +318,15 @@ func (s *SubqueryExpression) SQL() string {
 	return fmt.Sprintf("(%s)", stmtSQL(s.Subquery))
 }
 
+// SQL returns the parenthesized expression as "(expr)". The parentheses are
+// preserved so that AND/OR grouping survives a round-trip (see #519).
+func (p *ParenthesizedExpression) SQL() string {
+	if p == nil {
+		return ""
+	}
+	return fmt.Sprintf("(%s)", exprSQL(p.Expr))
+}
+
 // SQL returns the SQL representation of this ANY expression as "expr op ANY (subquery)".
 func (a *AnyExpression) SQL() string {
 	if a == nil {
diff --git a/pkg/sql/parser/expressions_literal.go b/pkg/sql/parser/expressions_literal.go
index 986ef8f..51a356d 100644
--- a/pkg/sql/parser/expressions_literal.go
+++ b/pkg/sql/parser/expressions_literal.go
@@ -333,7 +333,10 @@ func (p *Parser) parsePrimaryExpression() (ast.Expression, error) {
 			return p.parseArrayAccessExpression(expr)
 		}
 
-		return expr, nil
+		// Preserve grouping for a single parenthesized expression. Without this
+		// node the parentheses are dropped and AND/OR precedence changes on
+		// re-render, e.g. `(a OR b) AND c` → `a OR b AND c` (see #519).
+		return &ast.ParenthesizedExpression{Expr: expr, Pos: parenPos}, nil
 	}
 
 	if p.isType(models.TokenTypeExists) {
diff --git a/pkg/sql/security/scanner.go b/pkg/sql/security/scanner.go
index 298024c..830acdb 100644
--- a/pkg/sql/security/scanner.go
+++ b/pkg/sql/security/scanner.go
@@ -743,6 +743,8 @@ func (s *Scanner) scanExpression(expr ast.Expression, result *ScanResult, contex
 		if e.Expr != nil {
 			s.scanExpression(e.Expr, result, context)
 		}
+	case *ast.ParenthesizedExpression:
+		s.scanExpression(e.Expr, result, context)
 	}
 }
 
@@ -788,8 +790,9 @@ func (s *Scanner) isTautology(expr *ast.BinaryExpression) bool {
 	}
 
 	// Check for LiteralValue tautologies: 1=1, 2=2, 'a'='a', etc.
-	leftLit, leftIsLit := expr.Left.(*ast.LiteralValue)
-	rightLit, rightIsLit := expr.Right.(*ast.LiteralValue)
+	left, right := unwrapParens(expr.Left), unwrapParens(expr.Right)
+	leftLit, leftIsLit := left.(*ast.LiteralValue)
+	rightLit, rightIsLit := right.(*ast.LiteralValue)
 
 	if leftIsLit && rightIsLit {
 		// Same literal values
@@ -801,8 +804,8 @@ func (s *Scanner) isTautology(expr *ast.BinaryExpression) bool {
 	}
 
 	// Check for identifier tautologies: col=col
-	leftIdent, leftIsIdent := expr.Left.(*ast.Identifier)
-	rightIdent, rightIsIdent := expr.Right.(*ast.Identifier)
+	leftIdent, leftIsIdent := left.(*ast.Identifier)
+	rightIdent, rightIsIdent := right.(*ast.Identifier)
 
 	if leftIsIdent && rightIsIdent {
 		if leftIdent.Name == rightIdent.Name {
@@ -816,7 +819,7 @@ func (s *Scanner) isTautology(expr *ast.BinaryExpression) bool {
 // checkOrInjection checks for OR-based injection patterns.
 func (s *Scanner) checkOrInjection(expr *ast.BinaryExpression, result *ScanResult) {
 	// Check if the OR condition contains a tautology
-	if rightBin, ok := expr.Right.(*ast.BinaryExpression); ok {
+	if rightBin, ok := unwrapParens(expr.Right).(*ast.BinaryExpression); ok {
 		if s.isTautology(rightBin) {
 			finding := Finding{
 				Severity:    SeverityCritical,
@@ -831,7 +834,7 @@ func (s *Scanner) checkOrInjection(expr *ast.BinaryExpression, result *ScanResul
 		}
 	}
 
-	if leftBin, ok := expr.Left.(*ast.BinaryExpression); ok {
+	if leftBin, ok := unwrapParens(expr.Left).(*ast.BinaryExpression); ok {
 		if s.isTautology(leftBin) {
 			finding := Finding{
 				Severity:    SeverityCritical,
@@ -847,6 +850,18 @@ func (s *Scanner) checkOrInjection(expr *ast.BinaryExpression, result *ScanResul
 	}
 }
 
+// unwrapParens strips any number of enclosing ParenthesizedExpression nodes so
+// that grouping parentheses, e.g. `OR (1 = 1)`, do not hide injection patterns.
+func unwrapParens(expr ast.Expression) ast.Expression {
+	for {
+		p, ok := expr.(*ast.ParenthesizedExpression)
+		if !ok || p == nil {
+			return expr
+		}
+		expr = p.Expr
+	}
+}
+
 // checkUnionInjection analyzes UNION for potential data extraction.
 func (s *Scanner) checkUnionInjection(stmt *ast.SetOperation, result *ScanResult) {
 	// Check if right side SELECT has suspicious patterns
@@ -989,6 +1004,8 @@ func (s *Scanner) scanExpressionForDangerousFunctions(expr ast.Expression, resul
 		s.scanExpressionForDangerousFunctions(e.Right, result)
 	case *ast.UnaryExpression:
 		s.scanExpressionForDangerousFunctions(e.Expr, result)
+	case *ast.ParenthesizedExpression:
+		s.scanExpressionForDangerousFunctions(e.Expr, result)
 	}
 }
 
diff --git a/pkg/transform/tables.go b/pkg/transform/tables.go
index f2add4a..3b51d0c 100644
--- a/pkg/transform/tables.go
+++ b/pkg/transform/tables.go
@@ -169,6 +169,8 @@ func walkExpr(expr ast.Expression, fn func(ast.Expression) ast.Expression) ast.E
 		e.Expr = walkExpr(e.Expr, fn)
 	case *ast.UnaryExpression:
 		e.Expr = walkExpr(e.Expr, fn)
+	case *ast.ParenthesizedExpression:
+		e.Expr = walkExpr(e.Expr, fn)
 	case *ast.CastExpression:
 		e.Expr = walkExpr(e.Expr, fn)
 	case *ast.BetweenExpression:
@@ -294,6 +296,11 @@ func replaceTableInExpr(expr ast.Expression, old, new string) ast.Expression {
 	// For subquery-containing expressions, recurse into the full statement
 	// so that FROM/JOIN table names are also replaced.
 	switch e := expr.(type) {
+	case *ast.ParenthesizedExpression:
+		// Grouping parentheses are transparent: recurse so a wrapped subquery
+		// still gets its FROM/JOIN tables replaced.
+		e.Expr = replaceTableInExpr(e.Expr, old, new)
+		return e
 	case *ast.SubqueryExpression:
 		replaceTableInStmt(e.Subquery, old, new)
 		return e
REVERT_PATCH
