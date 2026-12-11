#!/bin/bash
# Control (must score 0): the full upstream change except 4644caf fix(ast): preserve IS NOT NULL and ClickHouse parametric aggregate params in output (#529)
# (its non-test Go changes are reverted after applying solution/solve.sh).
set -euo pipefail
cd "${REPO:-/workspace/repo}"
bash "${SOLUTION:-/solution/solve.sh}"
git apply -R --whitespace=nowarn <<'REVERT_PATCH'
diff --git a/pkg/sql/ast/pool_expression_release.go b/pkg/sql/ast/pool_expression_release.go
index 2eed773..56e7c94 100644
--- a/pkg/sql/ast/pool_expression_release.go
+++ b/pkg/sql/ast/pool_expression_release.go
@@ -267,6 +267,13 @@ func putExpressionImpl(expr Expression, depth int) {
 				}
 				e.Arguments[i] = nil
 			}
+			for i := range e.Parameters {
+				if e.Parameters[i] != nil {
+					workQueue = append(workQueue, e.Parameters[i])
+				}
+				e.Parameters[i] = nil
+			}
+			e.Parameters = e.Parameters[:0]
 			e.Arguments = e.Arguments[:0]
 			e.Name = ""
 			e.Over = nil
@@ -524,6 +531,7 @@ func putExpressionImpl(expr Expression, depth int) {
 // GetFunctionCall gets a FunctionCall from the pool
 func GetFunctionCall() *FunctionCall {
 	fc := functionCallPool.Get().(*FunctionCall)
+	fc.Parameters = fc.Parameters[:0]
 	fc.Arguments = fc.Arguments[:0]
 	return fc
 }
@@ -533,6 +541,11 @@ func PutFunctionCall(fc *FunctionCall) {
 	if fc == nil {
 		return
 	}
+	for i := range fc.Parameters {
+		PutExpression(fc.Parameters[i])
+		fc.Parameters[i] = nil
+	}
+	fc.Parameters = fc.Parameters[:0]
 	for i := range fc.Arguments {
 		PutExpression(fc.Arguments[i])
 		fc.Arguments[i] = nil
diff --git a/pkg/sql/ast/sql.go b/pkg/sql/ast/sql.go
index 9569cfe..4b4e76a 100644
--- a/pkg/sql/ast/sql.go
+++ b/pkg/sql/ast/sql.go
@@ -167,9 +167,14 @@ func (b *BinaryExpression) SQL() string {
 
 	upperOp := strings.ToUpper(op)
 
-	// Handle IS NULL / IS NOT NULL (right side is NULL literal)
-	if upperOp == "IS NULL" || upperOp == "IS NOT NULL" {
-		return fmt.Sprintf("%s %s", left, upperOp)
+	// Handle IS NULL / IS NOT NULL (right side is NULL literal).
+	// The parser stores the operator as "IS NULL" and uses the Not flag to
+	// disambiguate `IS NOT NULL`, so honour it here to avoid dropping NOT.
+	if upperOp == "IS NULL" {
+		if b.Not {
+			return fmt.Sprintf("%s IS NOT NULL", left)
+		}
+		return fmt.Sprintf("%s IS NULL", left)
 	}
 
 	// Handle special operators like LIKE, ILIKE, SIMILAR TO
@@ -340,6 +345,17 @@ func (f *FunctionCall) SQL() string {
 	sb := getBuilder()
 	defer putBuilder(sb)
 	sb.WriteString(f.Name)
+	if len(f.Parameters) > 0 {
+		// ClickHouse parametric aggregates: quantile(0.5)(x).
+		// Parameters are rendered in their own parenthesis group before args.
+		params := make([]string, len(f.Parameters))
+		for i, p := range f.Parameters {
+			params[i] = exprSQL(p)
+		}
+		sb.WriteString("(")
+		sb.WriteString(strings.Join(params, ", "))
+		sb.WriteString(")")
+	}
 	sb.WriteString("(")
 	if f.Distinct {
 		sb.WriteString("DISTINCT ")
REVERT_PATCH
