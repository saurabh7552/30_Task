#!/bin/bash
# Reference solution: the upstream change set 322d7ae8..3c1bb05f (oasdiff #1263 #1264 #1267 #1268 #1269 #1270
# #1272 #1275 #1287 #1291 #1273 #1292 #1285), i.e. exactly the source the reference binary is built from.
set -euo pipefail
cd "${REPO:-/workspace/repo}"
git apply --whitespace=nowarn <<'UPSTREAM_PATCH'
diff --git a/checker/api_change.go b/checker/api_change.go
index 203ee87d..e91db2a4 100644
--- a/checker/api_change.go
+++ b/checker/api_change.go
@@ -26,10 +26,20 @@ type ApiChange struct {
 	Path        string
 	Source      *load.Source
 
-	// claimed marks a change that a recognized schema transition explains
-	// (see transition_claims.go); claimed changes are dropped in favor of the
-	// transition's own finding. Set by WithSchema.
-	claimed bool
+	// schema is the node the change was computed from, kept so that a
+	// recognized transition there can claim the change (see
+	// transition_claims.go).
+	schema *diff.SchemaDiff
+	// root is the payload or parameter schema the walk started from, and
+	// propertyPath the path from it the change is reported at, kept so that a
+	// change below a schema several properties reach can list the others (see
+	// attachSharedSchemas).
+	root         *diff.SchemaDiff
+	propertyPath string
+
+	// sharedSchema is rendered after Details rather than stored there, so a
+	// check that sets its own details does not drop it.
+	sharedSchema *SharedSchema
 
 	// guards holds the document states observed at the change's location
 	// (a readOnly or writeOnly property). capByGuards derives the level
@@ -62,12 +72,12 @@ func NewApiChange(id string, config *Config, args []any, comment string, operati
 	}
 }
 
-// WithSchema returns a copy of the ApiChange with claimed set: the change is
-// claimed when a recognized transition at the given schema node (the node the
-// change was computed from) claims the change's rule (see
-// transition_claims.go). The node itself is not retained.
-func (a ApiChange) WithSchema(schemaDiff *diff.SchemaDiff) ApiChange {
-	a.claimed = claimedByTransition(schemaDiff, a.Id)
+// WithSchema returns a copy of the ApiChange that records the schema diff the
+// change was found in, the root schema the walk started from, and the property
+// path of the change (empty for a change to the root itself). A later call
+// replaces all three.
+func (a ApiChange) WithSchema(root *diff.SchemaDiff, schemaDiff *diff.SchemaDiff, propertyPath string) ApiChange {
+	a.root, a.schema, a.propertyPath = root, schemaDiff, propertyPath
 	return a
 }
 
@@ -105,6 +115,19 @@ func (c ApiChange) WithDetails(details string) ApiChange {
 	return c
 }
 
+// WithSharedSchema returns a copy of the ApiChange in a schema several
+// properties of its payload reach.
+func (c ApiChange) WithSharedSchema(shared *SharedSchema) ApiChange {
+	c.sharedSchema = shared
+	return c
+}
+
+// GetSharedSchema is nil unless several of the payload's properties reach the
+// schema the change is in or below.
+func (c ApiChange) GetSharedSchema() *SharedSchema {
+	return c.sharedSchema
+}
+
 func getAttributes(config *Config, operation *openapi3.Operation) map[string]any {
 	result := map[string]any{}
 	for _, tag := range config.Attributes {
@@ -143,7 +166,7 @@ func (c ApiChange) GetId() string {
 }
 
 func (c ApiChange) GetText(l Localizer) string {
-	return l(c.Id, colorizedValues(c.Args)...) + c.getDetailsSuffix()
+	return l(c.Id, colorizedValues(c.Args)...) + c.getDetailsSuffix(l, colorizedValues)
 }
 
 func (c ApiChange) GetArgs() []any {
@@ -151,7 +174,7 @@ func (c ApiChange) GetArgs() []any {
 }
 
 func (c ApiChange) GetUncolorizedText(l Localizer) string {
-	return l(c.Id, quotedValues(c.Args)...) + c.getDetailsSuffix()
+	return l(c.Id, quotedValues(c.Args)...) + c.getDetailsSuffix(l, quotedValues)
 }
 
 func (c ApiChange) GetComment(l Localizer) string {
@@ -168,11 +191,14 @@ func (c ApiChange) GetComment(l Localizer) string {
 	return strings.Join(parts, " ")
 }
 
-func (c ApiChange) getDetailsSuffix() string {
-	if c.Details == "" {
+// getDetailsSuffix takes the formatter applied to the message arguments, so a
+// value in the details looks the same as one in the message.
+func (c ApiChange) getDetailsSuffix(l Localizer, format func([]any) []any) string {
+	details := combineDetails(c.Details, c.sharedSchema.detail(l, format))
+	if details == "" {
 		return ""
 	}
-	return " " + c.Details
+	return " " + details
 }
 
 func (c ApiChange) GetLevel() Level {
diff --git a/checker/api_change_export_test.go b/checker/api_change_export_test.go
new file mode 100644
index 00000000..447a5c21
--- /dev/null
+++ b/checker/api_change_export_test.go
@@ -0,0 +1,9 @@
+package checker
+
+// WithoutSchemaDiffs clears the fields that point into the diff. A test in
+// checker_test cannot set them on its expected value, so it clears them on the
+// actual one before comparing.
+func (c ApiChange) WithoutSchemaDiffs() ApiChange {
+	c.schema, c.root, c.propertyPath = nil, nil, ""
+	return c
+}
diff --git a/checker/api_change_test.go b/checker/api_change_test.go
index 32cf6b0a..940ff82b 100644
--- a/checker/api_change_test.go
+++ b/checker/api_change_test.go
@@ -4,6 +4,7 @@ import (
 	"testing"
 
 	"github.com/oasdiff/oasdiff/checker"
+	"github.com/oasdiff/oasdiff/checker/location"
 	"github.com/oasdiff/oasdiff/load"
 	"github.com/stretchr/testify/require"
 )
@@ -18,8 +19,8 @@ var apiChange = checker.ApiChange{
 	Path:        "/test",
 	Source:      load.NewSource("source"),
 	CommonChange: checker.CommonChange{
-		BaseSource:     checker.NewSource("base.yaml", 10, 5),
-		RevisionSource: checker.NewSource("revision.yaml", 12, 7),
+		BaseSource:     location.NewSource("base.yaml", 10, 5),
+		RevisionSource: location.NewSource("revision.yaml", 12, 7),
 	},
 	SourceFile:      "sourceFile",
 	SourceLine:      1,
@@ -85,3 +86,50 @@ func TestApiChange_MultiLineError_NoComment(t *testing.T) {
 
 	require.Equal(t, "error\t[change_id] at source\n\tin API GET /test\n\t\tThis is a breaking change.", apiChangeNoComment.MultiLineError(MockLocalizer, checker.ColorNever))
 }
+
+func TestApiChange_SourceFile(t *testing.T) {
+	apiChangeSourceFile := apiChange
+	apiChangeSourceFile.SourceFile = ""
+	apiChangeSourceFile.Source = load.NewSource("spec.yaml")
+
+	require.Equal(t, "spec.yaml", apiChangeSourceFile.GetSourceFile())
+}
+
+func TestApiChange_SourceUrl(t *testing.T) {
+	apiChangeSourceFile := apiChange
+	apiChangeSourceFile.SourceFile = ""
+	apiChangeSourceFile.Source = load.NewSource("http://google.com/spec.yaml")
+
+	require.Equal(t, "", apiChangeSourceFile.GetSourceFile())
+}
+
+func TestApiChangeWithSources_DirectConstruction(t *testing.T) {
+	// Test direct construction of ApiChange with BaseSource and RevisionSource
+	baseSource := location.NewSource("base.yaml", 10, 5)
+	revisionSource := location.NewSource("revision.yaml", 12, 7)
+
+	change := checker.ApiChange{
+		Id:        "test-id",
+		Args:      []any{"arg1"},
+		Comment:   "test comment",
+		Level:     checker.INFO,
+		Operation: "GET",
+		Path:      "/test",
+		CommonChange: checker.CommonChange{
+			BaseSource:     baseSource,
+			RevisionSource: revisionSource,
+		},
+	}
+
+	// Test that the new fields are set correctly
+	require.Equal(t, baseSource, change.GetBaseSource())
+	require.Equal(t, revisionSource, change.GetRevisionSource())
+	require.NotEmpty(t, change.GetBaseSource())
+	require.NotEmpty(t, change.GetRevisionSource())
+	require.Equal(t, "base.yaml", change.GetBaseSource().File)
+	require.Equal(t, 10, change.GetBaseSource().Line)
+	require.Equal(t, 5, change.GetBaseSource().Column)
+	require.Equal(t, "revision.yaml", change.GetRevisionSource().File)
+	require.Equal(t, 12, change.GetRevisionSource().Line)
+	require.Equal(t, 7, change.GetRevisionSource().Column)
+}
diff --git a/checker/bound_rules.go b/checker/bound_rules.go
index 274ced78..4a5bb627 100644
--- a/checker/bound_rules.go
+++ b/checker/bound_rules.go
@@ -3,7 +3,9 @@ package checker
 import (
 	"sync"
 
+	"github.com/oasdiff/oasdiff/checker/location"
 	"github.com/oasdiff/oasdiff/checker/rules"
+	"github.com/oasdiff/oasdiff/checker/schemawalk"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -275,7 +277,7 @@ func boundChanges(info mediaTypeInfo, direction Direction, operationsSources *di
 	info.walkProperties(func(p propertyInfo) {
 		result = append(result, boundSchemaChanges(p.propertyDiff, direction, "property", operationsSources, info.operationItem,
 			func(values []any) []any {
-				args := append([]any{propertyFullName(p.propertyPath, p.propertyName)}, values...)
+				args := append([]any{schemawalk.PropertyFullName(p.propertyPath, p.propertyName)}, values...)
 				if direction == DirectionResponse {
 					args = append(args, info.responseStatus)
 				}
@@ -313,7 +315,7 @@ func boundSchemaChanges(
 			continue
 		}
 		effect, _ := boundEffect(spec.polarity, action)
-		baseSource, revisionSource := SchemaFieldSources(operationsSources, methodDiff, schemaDiff, spec.keyword)
+		baseSource, revisionSource := location.SchemaFieldSources(operationsSources, methodDiff, schemaDiff, spec.keyword)
 		result = append(result, newChange(
 			id,
 			args(values),
diff --git a/checker/change.go b/checker/change.go
index cc73c940..71a6f38c 100644
--- a/checker/change.go
+++ b/checker/change.go
@@ -1,5 +1,11 @@
 package checker
 
+import "github.com/oasdiff/oasdiff/checker/location"
+
+// Source is where a change is in a spec. It is defined with the functions
+// that find it, and named here because the change types hold it.
+type Source = location.Source
+
 type Change interface {
 	GetSection() string
 	IsBreaking() bool
diff --git a/checker/changes.go b/checker/changes.go
index 55bfa23b..5ddf0b22 100644
--- a/checker/changes.go
+++ b/checker/changes.go
@@ -46,5 +46,15 @@ func CompareChanges(a, b Change) int {
 			return c
 		}
 	}
-	return 0
+	return cmp.Compare(details(a), details(b))
+}
+
+// details is the part of a change's message that is not an argument, such as
+// the media type, which is all that tells apart the same change reported for
+// two media types.
+func details(c Change) string {
+	if apiChange, ok := c.(ApiChange); ok {
+		return apiChange.Details
+	}
+	return ""
 }
diff --git a/checker/changes_test.go b/checker/changes_test.go
index a3fc3ee5..97155498 100644
--- a/checker/changes_test.go
+++ b/checker/changes_test.go
@@ -142,3 +142,13 @@ func TestCompareChanges_Equal(t *testing.T) {
 	result := checker.CompareChanges(a, b)
 	require.Equal(t, 0, result)
 }
+
+// Two changes that differ only in their media type are different changes, so
+// they must not sort as equal: their order would then follow map iteration.
+func TestCompareChanges_Details(t *testing.T) {
+	json := checker.ApiChange{Id: "change_id", Operation: "POST", Path: "/pets", Details: "(media type: application/json)"}
+	xml := checker.ApiChange{Id: "change_id", Operation: "POST", Path: "/pets", Details: "(media type: application/xml)"}
+
+	require.Negative(t, checker.CompareChanges(json, xml))
+	require.Positive(t, checker.CompareChanges(xml, json))
+}
diff --git a/checker/check_added_required_request_body.go b/checker/check_added_required_request_body.go
index 5c674e23..fada5c76 100644
--- a/checker/check_added_required_request_body.go
+++ b/checker/check_added_required_request_body.go
@@ -1,6 +1,7 @@
 package checker
 
 import (
+	"github.com/oasdiff/oasdiff/checker/location"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -30,7 +31,7 @@ func AddedRequestBodyCheck(diffReport *diff.Diff, operationsSources *diff.Operat
 					id = AddedRequiredRequestBodyId
 				}
 
-				revisionSource := requestBodySource(operationsSources, operationItem.Revision)
+				revisionSource := location.RequestBodySource(operationsSources, operationItem.Revision)
 				result = append(result, opInfo.NewApiChange(
 					id,
 					nil,
diff --git a/checker/check_api_added.go b/checker/check_api_added.go
index f963f874..5a2e1c4a 100644
--- a/checker/check_api_added.go
+++ b/checker/check_api_added.go
@@ -2,6 +2,7 @@ package checker
 
 import (
 	"github.com/getkin/kin-openapi/openapi3"
+	"github.com/oasdiff/oasdiff/checker/location"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -26,8 +27,8 @@ func APIAddedCheck(diffReport *diff.Diff, operationsSources *diff.OperationsSour
 			method,
 			path,
 		).WithSources(
-			NewEmptySource(),
-			NewSourceFromOrigin(operationsSources, operation, operation.Origin),
+			location.NewEmptySource(),
+			location.NewSourceFromOrigin(operationsSources, operation, operation.Origin),
 		))
 	}
 
diff --git a/checker/check_api_added_test.go b/checker/check_api_added_test.go
index 6eabb887..37a2a2ed 100644
--- a/checker/check_api_added_test.go
+++ b/checker/check_api_added_test.go
@@ -4,6 +4,7 @@ import (
 	"testing"
 
 	"github.com/oasdiff/oasdiff/checker"
+	"github.com/oasdiff/oasdiff/checker/location"
 	"github.com/oasdiff/oasdiff/diff"
 	"github.com/stretchr/testify/require"
 )
@@ -40,7 +41,7 @@ func TestApiAdded_DetectsNewPathsAndNewOperations(t *testing.T) {
 	require.Equal(t, "GET", e1.Operation)
 	require.Equal(t, "/api/test3", e1.Path)
 	require.Empty(t, e1.GetBaseSource())
-	require.Equal(t, checker.NewSource("../data/new_endpoints/revision.yaml", 27, 5).WithEnd(30, 26), e1.GetRevisionSource())
+	require.Equal(t, location.NewSource("../data/new_endpoints/revision.yaml", 27, 5).WithEnd(30, 26), e1.GetRevisionSource())
 }
 
 // new paths or path operations
@@ -65,5 +66,5 @@ func TestApiAdded_DetectsModifiedPathsWithPathParam(t *testing.T) {
 	require.Equal(t, "POST", e0.Operation)
 	require.Equal(t, "/api/test/{id}", e0.Path)
 	require.Empty(t, e0.GetBaseSource())
-	require.Equal(t, checker.NewSource("../data/new_endpoints/revision_with_path_param.yaml", 15, 5).WithEnd(18, 26), e0.GetRevisionSource())
+	require.Equal(t, location.NewSource("../data/new_endpoints/revision_with_path_param.yaml", 15, 5).WithEnd(18, 26), e0.GetRevisionSource())
 }
diff --git a/checker/check_api_deprecation.go b/checker/check_api_deprecation.go
index c81f138f..19483c5b 100644
--- a/checker/check_api_deprecation.go
+++ b/checker/check_api_deprecation.go
@@ -6,6 +6,7 @@ import (
 	"time"
 
 	"cloud.google.com/go/civil"
+	"github.com/oasdiff/oasdiff/checker/location"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -55,7 +56,7 @@ func APIDeprecationCheck(diffReport *diff.Diff, operationsSources *diff.Operatio
 		}
 		for operation, operationDiff := range pathItem.OperationsDiff.Modified {
 			op := pathItem.Revision.GetOperation(operation)
-			baseSource, revisionSource := operationFieldSources(operationsSources, operationDiff, "deprecated")
+			baseSource, revisionSource := location.OperationFieldSources(operationsSources, operationDiff, "deprecated")
 
 			if operationDiff.DeprecatedDiff == nil {
 				continue
diff --git a/checker/check_api_operation_id_updated.go b/checker/check_api_operation_id_updated.go
index 571856bc..e32cfb91 100644
--- a/checker/check_api_operation_id_updated.go
+++ b/checker/check_api_operation_id_updated.go
@@ -1,6 +1,7 @@
 package checker
 
 import (
+	"github.com/oasdiff/oasdiff/checker/location"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -25,7 +26,7 @@ func APIOperationIdUpdatedCheck(diffReport *diff.Diff, operationsSources *diff.O
 				continue
 			}
 
-			baseSource, revisionSource := operationFieldSources(operationsSources, operationItem, "operationId")
+			baseSource, revisionSource := location.OperationFieldSources(operationsSources, operationItem, "operationId")
 
 			op := pathItem.Base.GetOperation(operation)
 			id := APIOperationIdRemovedId
diff --git a/checker/check_api_removed.go b/checker/check_api_removed.go
index 24f2113e..0a2dd1b1 100644
--- a/checker/check_api_removed.go
+++ b/checker/check_api_removed.go
@@ -4,6 +4,7 @@ import (
 	"time"
 
 	"cloud.google.com/go/civil"
+	"github.com/oasdiff/oasdiff/checker/location"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -76,8 +77,8 @@ func checkRemovedOperations(pathsDiff *diff.PathsDiff, operationsSources *diff.O
 
 func checkAPIRemoval(opInfo opInfo, isPath bool) Change {
 
-	baseSource := NewSourceFromOrigin(opInfo.operationsSources, opInfo.operation, opInfo.operation.Origin)
-	revisionSource := NewEmptySource()
+	baseSource := location.NewSourceFromOrigin(opInfo.operationsSources, opInfo.operation, opInfo.operation.Origin)
+	revisionSource := location.NewEmptySource()
 
 	if !opInfo.operation.Deprecated {
 		return opInfo.NewApiChange(
diff --git a/checker/check_api_removed_test.go b/checker/check_api_removed_test.go
index e22ee42b..f1c4dffe 100644
--- a/checker/check_api_removed_test.go
+++ b/checker/check_api_removed_test.go
@@ -5,6 +5,7 @@ import (
 
 	"github.com/getkin/kin-openapi/openapi3"
 	"github.com/oasdiff/oasdiff/checker"
+	"github.com/oasdiff/oasdiff/checker/location"
 	"github.com/oasdiff/oasdiff/diff"
 	"github.com/stretchr/testify/require"
 )
@@ -15,7 +16,7 @@ func TestBreaking_DeletedPath(t *testing.T) {
 	errs := d(t, diff.NewConfig(), 1, 701, loader)
 	requireSingleChange(t, errs, checker.APIPathRemovedWithoutDeprecationId)
 	require.Equal(t, "api path removed without deprecation", errs[0].GetUncolorizedText(checker.NewDefaultLocalizer()))
-	require.Equal(t, checker.NewSource("../data/openapi-test1.yaml", 175, 5).WithEnd(232, 29), errs[0].GetBaseSource())
+	require.Equal(t, location.NewSource("../data/openapi-test1.yaml", 175, 5).WithEnd(232, 29), errs[0].GetBaseSource())
 	require.Empty(t, errs[0].GetRevisionSource())
 }
 
@@ -32,7 +33,7 @@ func TestBreaking_DeletedOp(t *testing.T) {
 	require.NotEmpty(t, errs)
 	requireSingleChange(t, errs, checker.APIRemovedWithoutDeprecationId)
 	require.Equal(t, "api removed without deprecation", errs[0].GetUncolorizedText(checker.NewDefaultLocalizer()))
-	require.Equal(t, checker.NewSource("../data/openapi-test1.yaml", 0, 0), errs[0].GetBaseSource())
+	require.Equal(t, location.NewSource("../data/openapi-test1.yaml", 0, 0), errs[0].GetBaseSource())
 	require.Empty(t, errs[0].GetRevisionSource())
 }
 
@@ -67,7 +68,7 @@ func TestBreaking_RemoveBeforeSunset(t *testing.T) {
 	require.NotEmpty(t, errs)
 	requireSingleChange(t, errs, checker.APIRemovedBeforeSunsetId)
 	require.Equal(t, "api removed before the sunset date `9999-08-10`", errs[0].GetUncolorizedText(checker.NewDefaultLocalizer()))
-	require.Equal(t, checker.NewSource("../data/deprecation/deprecated-future.yaml", 11, 5).WithEnd(16, 26), errs[0].GetBaseSource())
+	require.Equal(t, location.NewSource("../data/deprecation/deprecated-future.yaml", 11, 5).WithEnd(16, 26), errs[0].GetBaseSource())
 	require.Empty(t, errs[0].GetRevisionSource())
 }
 
@@ -87,7 +88,7 @@ func TestBreaking_DeprecationNoSunset(t *testing.T) {
 	requireSingleChange(t, errs, checker.APIRemovedWithDeprecationId)
 	require.Equal(t, "api removed with deprecation", errs[0].GetUncolorizedText(checker.NewDefaultLocalizer()))
 	require.Equal(t, checker.INFO, errs[0].GetLevel())
-	require.Equal(t, checker.NewSource("../data/deprecation/deprecated-no-sunset.yaml", 11, 5).WithEnd(15, 26), errs[0].GetBaseSource())
+	require.Equal(t, location.NewSource("../data/deprecation/deprecated-no-sunset.yaml", 11, 5).WithEnd(15, 26), errs[0].GetBaseSource())
 	require.Empty(t, errs[0].GetRevisionSource())
 }
 
@@ -143,7 +144,7 @@ func TestBreaking_RemovedPathForAlphaBreaking(t *testing.T) {
 	errs := checker.CheckBackwardCompatibility(singleCheckConfig(checker.APIRemovedCheck), d, osm)
 	requireSingleChange(t, errs, checker.APIPathRemovedWithoutDeprecationId)
 	require.Equal(t, "api path removed without deprecation", errs[0].GetUncolorizedText(checker.NewDefaultLocalizer()))
-	require.Equal(t, checker.NewSource("../data/deprecation/base-alpha-stability.yaml", 7, 5).WithEnd(10, 26), errs[0].GetBaseSource())
+	require.Equal(t, location.NewSource("../data/deprecation/base-alpha-stability.yaml", 7, 5).WithEnd(10, 26), errs[0].GetBaseSource())
 	require.Empty(t, errs[0].GetRevisionSource())
 }
 
@@ -161,7 +162,7 @@ func TestBreaking_RemovedPathForDraftBreaking(t *testing.T) {
 	errs := checker.CheckBackwardCompatibility(singleCheckConfig(checker.APIRemovedCheck), d, osm)
 	requireSingleChange(t, errs, checker.APIPathRemovedWithoutDeprecationId)
 	require.Equal(t, "api path removed without deprecation", errs[0].GetUncolorizedText(checker.NewDefaultLocalizer()))
-	require.Equal(t, checker.NewSource("../data/deprecation/base-draft-stability.yaml", 7, 5).WithEnd(10, 26), errs[0].GetBaseSource())
+	require.Equal(t, location.NewSource("../data/deprecation/base-draft-stability.yaml", 7, 5).WithEnd(10, 26), errs[0].GetBaseSource())
 	require.Empty(t, errs[0].GetRevisionSource())
 }
 
@@ -196,7 +197,7 @@ func TestBreaking_DeprecationPathMixed(t *testing.T) {
 	require.NotEmpty(t, errs)
 	requireSingleChange(t, errs, checker.APIPathRemovedBeforeSunsetId)
 	require.Equal(t, "api path removed before the sunset date `9999-08-10`", errs[0].GetUncolorizedText(checker.NewDefaultLocalizer()))
-	require.Equal(t, checker.NewSource("../data/deprecation/deprecated-path-mixed.yaml", 18, 5).WithEnd(23, 26), errs[0].GetBaseSource())
+	require.Equal(t, location.NewSource("../data/deprecation/deprecated-path-mixed.yaml", 18, 5).WithEnd(23, 26), errs[0].GetBaseSource())
 	require.Empty(t, errs[0].GetRevisionSource())
 }
 
@@ -221,7 +222,7 @@ func TestBreaking_PathDeprecationNoSunset(t *testing.T) {
 
 	require.Equal(t, "api path removed with deprecation", errs[1].GetUncolorizedText(checker.NewDefaultLocalizer()))
 	require.Equal(t, checker.INFO, errs[1].GetLevel())
-	require.Equal(t, checker.NewSource("../data/deprecation/deprecated-path-no-sunset.yaml", 12, 5).WithEnd(16, 26), errs[0].GetBaseSource())
+	require.Equal(t, location.NewSource("../data/deprecation/deprecated-path-no-sunset.yaml", 12, 5).WithEnd(16, 26), errs[0].GetBaseSource())
 	require.Empty(t, errs[0].GetRevisionSource())
 }
 
@@ -242,7 +243,7 @@ func TestBreaking_RemoveEndpointWithInvalidSunset(t *testing.T) {
 	requireSingleChange(t, errs, checker.APIPathSunsetParseId)
 	require.Equal(t, "failed to parse sunset date: `sunset date doesn't conform with RFC3339: invalid-date`", errs[0].GetUncolorizedText(checker.NewDefaultLocalizer()))
 	require.Equal(t, "../data/deprecation/deprecated-invalid.yaml", errs[0].GetSource())
-	require.Equal(t, checker.NewSource("../data/deprecation/deprecated-invalid.yaml", 11, 5).WithEnd(16, 26), errs[0].GetBaseSource())
+	require.Equal(t, location.NewSource("../data/deprecation/deprecated-invalid.yaml", 11, 5).WithEnd(16, 26), errs[0].GetBaseSource())
 	require.Empty(t, errs[0].GetRevisionSource())
 }
 
@@ -262,6 +263,6 @@ func TestBreaking_DeprecationPathMixed_RFC3339_Sunset(t *testing.T) {
 	require.NotEmpty(t, errs)
 	requireSingleChange(t, errs, checker.APIPathRemovedBeforeSunsetId)
 	require.Equal(t, "api path removed before the sunset date `9999-08-10`", errs[0].GetUncolorizedText(checker.NewDefaultLocalizer()))
-	require.Equal(t, checker.NewSource("../data/deprecation/deprecated-path-mixed-rfc3339-sunset.yaml", 19, 5).WithEnd(24, 26), errs[0].GetBaseSource())
+	require.Equal(t, location.NewSource("../data/deprecation/deprecated-path-mixed-rfc3339-sunset.yaml", 19, 5).WithEnd(24, 26), errs[0].GetBaseSource())
 	require.Empty(t, errs[0].GetRevisionSource())
 }
diff --git a/checker/check_api_security_updated.go b/checker/check_api_security_updated.go
index 08dd7d0b..381ce5c1 100644
--- a/checker/check_api_security_updated.go
+++ b/checker/check_api_security_updated.go
@@ -1,6 +1,7 @@
 package checker
 
 import (
+	"github.com/oasdiff/oasdiff/checker/location"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -24,8 +25,8 @@ func checkGlobalSecurity(diffReport *diff.Diff) Changes {
 	// The document-root "security" field location in each spec; nil when origin
 	// tracking is off. Added/scope-added are reported against the revision, the
 	// rest against the base, matching the add/remove source convention.
-	baseSource := sourceFromField(diffReport.SecurityDiff.BaseOrigin, "security")
-	revisionSource := sourceFromField(diffReport.SecurityDiff.RevisionOrigin, "security")
+	baseSource := location.SourceFromField(diffReport.SecurityDiff.BaseOrigin, "security")
+	revisionSource := location.SourceFromField(diffReport.SecurityDiff.RevisionOrigin, "security")
 
 	for _, addedSecurity := range diffReport.SecurityDiff.Added {
 		result = append(result, SecurityChange{
@@ -84,8 +85,8 @@ func APISecurityUpdatedCheck(diffReport *diff.Diff, operationsSources *diff.Oper
 				continue
 			}
 
-			baseSource := securitySource(operationsSources, operationItem.Base)
-			revisionSource := securitySource(operationsSources, operationItem.Revision)
+			baseSource := location.SecuritySource(operationsSources, operationItem.Base)
+			revisionSource := location.SecuritySource(operationsSources, operationItem.Revision)
 
 			opInfo := newOpInfoFromDiff(config, operationItem, operationsSources, operation, path)
 
diff --git a/checker/check_api_stability_level.go b/checker/check_api_stability_level.go
index 088334ca..1f040e65 100644
--- a/checker/check_api_stability_level.go
+++ b/checker/check_api_stability_level.go
@@ -5,6 +5,7 @@ import (
 	"fmt"
 
 	"github.com/getkin/kin-openapi/openapi3"
+	"github.com/oasdiff/oasdiff/checker/location"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -41,18 +42,18 @@ func checkInvalidStabilityLevels(config *Config, diffReport *diff.Diff, operatio
 		}
 		for operation, operationItem := range pathDiff.OperationsDiff.Modified {
 			if _, err := getStabilityLevel(pathDiff.Base.GetOperation(operation).Extensions); err != nil {
-				baseSource := stabilityFieldSource(operationsSources, operationItem.Base, operationItem.Base.Origin)
+				baseSource := location.StabilityFieldSource(operationsSources, operationItem.Base, operationItem.Base.Origin)
 				result = append(result, getAPIInvalidStabilityLevel(config, operationItem.Base, operationsSources, operation, path, err).WithSources(baseSource, nil))
 			}
 			if _, err := getStabilityLevel(pathDiff.Revision.GetOperation(operation).Extensions); err != nil {
-				revisionSource := stabilityFieldSource(operationsSources, operationItem.Revision, operationItem.Revision.Origin)
+				revisionSource := location.StabilityFieldSource(operationsSources, operationItem.Revision, operationItem.Revision.Origin)
 				result = append(result, getAPIInvalidStabilityLevel(config, operationItem.Revision, operationsSources, operation, path, err).WithSources(nil, revisionSource))
 			}
 		}
 		for _, operation := range pathDiff.OperationsDiff.Deleted {
 			operationItem := pathDiff.Base.GetOperation(operation)
 			if _, err := getStabilityLevel(operationItem.Extensions); err != nil {
-				baseSource := stabilityFieldSource(operationsSources, operationItem, operationItem.Origin)
+				baseSource := location.StabilityFieldSource(operationsSources, operationItem, operationItem.Origin)
 				result = append(result, getAPIInvalidStabilityLevel(config, operationItem, operationsSources, operation, path, err).WithSources(baseSource, nil))
 			}
 		}
@@ -63,7 +64,7 @@ func checkInvalidStabilityLevels(config *Config, diffReport *diff.Diff, operatio
 		pathVal := diffReport.PathsDiff.Base.Value(path)
 		for operation, operationItem := range pathVal.Operations() {
 			if _, err := getStabilityLevel(pathVal.GetOperation(operation).Extensions); err != nil {
-				baseSource := stabilityFieldSource(operationsSources, operationItem, operationItem.Origin)
+				baseSource := location.StabilityFieldSource(operationsSources, operationItem, operationItem.Origin)
 				result = append(result, getAPIInvalidStabilityLevel(config, operationItem, operationsSources, operation, path, err).WithSources(baseSource, nil))
 			}
 		}
@@ -115,8 +116,8 @@ func checkStabilityLevelChanged(config *Config, diffReport *diff.Diff, operation
 				changeId = APIStabilityDecreasedId
 			}
 
-			baseSource := stabilityFieldSource(operationsSources, pathDiff.Base.GetOperation(operation), pathDiff.Base.GetOperation(operation).Origin)
-			revisionSource := stabilityFieldSource(operationsSources, operationItem.Revision, operationItem.Revision.Origin)
+			baseSource := location.StabilityFieldSource(operationsSources, pathDiff.Base.GetOperation(operation), pathDiff.Base.GetOperation(operation).Origin)
+			revisionSource := location.StabilityFieldSource(operationsSources, operationItem.Revision, operationItem.Revision.Origin)
 
 			opInfo := newOpInfoFromDiff(config, operationItem, operationsSources, operation, path)
 			result = append(result, opInfo.NewApiChange(
diff --git a/checker/check_api_sunset_changed.go b/checker/check_api_sunset_changed.go
index 50aac0c5..b31718e8 100644
--- a/checker/check_api_sunset_changed.go
+++ b/checker/check_api_sunset_changed.go
@@ -5,6 +5,7 @@ import (
 	"time"
 
 	"cloud.google.com/go/civil"
+	"github.com/oasdiff/oasdiff/checker/location"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -26,7 +27,7 @@ func APISunsetChangedCheck(diffReport *diff.Diff, operationsSources *diff.Operat
 		for operation, operationDiff := range pathItem.OperationsDiff.Modified {
 			opRevision := pathItem.Revision.GetOperation(operation)
 			opBase := pathItem.Base.GetOperation(operation)
-			baseSource, revisionSource := operationFieldSources(operationsSources, operationDiff, diff.SunsetExtension)
+			baseSource, revisionSource := location.OperationFieldSources(operationsSources, operationDiff, diff.SunsetExtension)
 
 			if !opRevision.Deprecated {
 				continue
diff --git a/checker/check_api_tag_updated.go b/checker/check_api_tag_updated.go
index 4d5024c7..da4ff448 100644
--- a/checker/check_api_tag_updated.go
+++ b/checker/check_api_tag_updated.go
@@ -1,6 +1,7 @@
 package checker
 
 import (
+	"github.com/oasdiff/oasdiff/checker/location"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -27,7 +28,7 @@ func APITagUpdatedCheck(diffReport *diff.Diff, operationsSources *diff.Operation
 
 			baseOp := pathItem.Base.GetOperation(operation)
 			revisionOp := pathItem.Revision.GetOperation(operation)
-			fieldBase, fieldRevision := operationFieldSources(operationsSources, operationItem, "tags")
+			fieldBase, fieldRevision := location.OperationFieldSources(operationsSources, operationItem, "tags")
 
 			for _, tag := range operationItem.TagsDiff.Deleted {
 				result = append(result, NewApiChange(
@@ -39,7 +40,7 @@ func APITagUpdatedCheck(diffReport *diff.Diff, operationsSources *diff.Operation
 					baseOp,
 					operation,
 					path,
-				).WithSources(sequenceItemSource(operationsSources, baseOp, "tags", tag, fieldBase), nil))
+				).WithSources(location.SequenceItemSource(operationsSources, baseOp, "tags", tag, fieldBase), nil))
 			}
 
 			for _, tag := range operationItem.TagsDiff.Added {
@@ -52,7 +53,7 @@ func APITagUpdatedCheck(diffReport *diff.Diff, operationsSources *diff.Operation
 					baseOp,
 					operation,
 					path,
-				).WithSources(nil, sequenceItemSource(operationsSources, revisionOp, "tags", tag, fieldRevision)))
+				).WithSources(nil, location.SequenceItemSource(operationsSources, revisionOp, "tags", tag, fieldRevision)))
 			}
 		}
 	}
diff --git a/checker/check_components_schemas_removed.go b/checker/check_components_schemas_removed.go
index 1d1e503d..3ebb4905 100644
--- a/checker/check_components_schemas_removed.go
+++ b/checker/check_components_schemas_removed.go
@@ -1,6 +1,7 @@
 package checker
 
 import (
+	"github.com/oasdiff/oasdiff/checker/location"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -23,7 +24,7 @@ func APIComponentsSchemaRemovedCheck(diffReport *diff.Diff, operationsSources *d
 	for _, deletedSchema := range diffReport.ComponentsDiff.SchemasDiff.Deleted {
 		var baseSource *Source
 		if ref := diffReport.ComponentsDiff.SchemasDiff.Base[deletedSchema]; ref != nil && ref.Value != nil {
-			baseSource = sourceFromOrigin(ref.Value.Origin)
+			baseSource = location.SourceFromOrigin(ref.Value.Origin)
 		}
 		result = append(result, ComponentChange{
 			Id:        APISchemasRemovedId,
diff --git a/checker/check_components_security_updated.go b/checker/check_components_security_updated.go
index 5de3c3b5..f9c1e71a 100644
--- a/checker/check_components_security_updated.go
+++ b/checker/check_components_security_updated.go
@@ -1,6 +1,7 @@
 package checker
 
 import (
+	"github.com/oasdiff/oasdiff/checker/location"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -98,7 +99,7 @@ func APIComponentsSecurityUpdatedCheck(diffReport *diff.Diff, operationsSources
 	for _, updatedSecurity := range diffReport.ComponentsDiff.SecuritySchemesDiff.Added {
 		var revisionSource *Source
 		if ref := diffReport.ComponentsDiff.SecuritySchemesDiff.Revision[updatedSecurity]; ref != nil && ref.Value != nil {
-			revisionSource = sourceFromOrigin(ref.Value.Origin)
+			revisionSource = location.SourceFromOrigin(ref.Value.Origin)
 		}
 		result = append(result, ComponentChange{
 			Id:        APIComponentsSecurityAddedId,
@@ -111,7 +112,7 @@ func APIComponentsSecurityUpdatedCheck(diffReport *diff.Diff, operationsSources
 	for _, updatedSecurity := range diffReport.ComponentsDiff.SecuritySchemesDiff.Deleted {
 		var baseSource *Source
 		if ref := diffReport.ComponentsDiff.SecuritySchemesDiff.Base[updatedSecurity]; ref != nil && ref.Value != nil {
-			baseSource = sourceFromOrigin(ref.Value.Origin)
+			baseSource = location.SourceFromOrigin(ref.Value.Origin)
 		}
 		result = append(result, ComponentChange{
 			Id:        APIComponentsSecurityRemovedId,
@@ -124,10 +125,10 @@ func APIComponentsSecurityUpdatedCheck(diffReport *diff.Diff, operationsSources
 	for updatedSecurityName, updatedSecurity := range diffReport.ComponentsDiff.SecuritySchemesDiff.Modified {
 		var baseSource, revisionSource *Source
 		if ref := diffReport.ComponentsDiff.SecuritySchemesDiff.Base[updatedSecurityName]; ref != nil && ref.Value != nil {
-			baseSource = sourceFromOrigin(ref.Value.Origin)
+			baseSource = location.SourceFromOrigin(ref.Value.Origin)
 		}
 		if ref := diffReport.ComponentsDiff.SecuritySchemesDiff.Revision[updatedSecurityName]; ref != nil && ref.Value != nil {
-			revisionSource = sourceFromOrigin(ref.Value.Origin)
+			revisionSource = location.SourceFromOrigin(ref.Value.Origin)
 		}
 
 		result = append(result, checkOAuthUpdates(updatedSecurity, updatedSecurityName, baseSource, revisionSource)...)
diff --git a/checker/check_media_type_schema_existence.go b/checker/check_media_type_schema_existence.go
index e7f2f735..30c8a109 100644
--- a/checker/check_media_type_schema_existence.go
+++ b/checker/check_media_type_schema_existence.go
@@ -2,6 +2,7 @@ package checker
 
 import (
 	"github.com/getkin/kin-openapi/openapi3"
+	"github.com/oasdiff/oasdiff/checker/location"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -74,14 +75,14 @@ func MediaTypeSchemaExistenceCheck(diffReport *diff.Diff, operationsSources *dif
 							}
 							result = append(result, opInfo.NewApiChange(
 								id, mediaTypeSchemaArgs(id, mediaType, ""), "",
-							).WithSources(nil, requestBodyMediaTypeSource(operationsSources, operationItem.Revision, mediaType)))
+							).WithSources(nil, location.RequestBodyMediaTypeSource(operationsSources, operationItem.Revision, mediaType)))
 						} else if removed {
 							if regular && classifyOneSidedSchema(requestMediaTypeSchema(operationItem.Base, mediaType)) == oneSidedSchemaNoContract {
 								continue
 							}
 							result = append(result, opInfo.NewApiChange(
 								schema.removedId, []any{mediaType}, "",
-							).WithSources(requestBodyMediaTypeSource(operationsSources, operationItem.Base, mediaType), nil))
+							).WithSources(location.RequestBodyMediaTypeSource(operationsSources, operationItem.Base, mediaType), nil))
 						}
 					}
 				}
@@ -95,8 +96,8 @@ func MediaTypeSchemaExistenceCheck(diffReport *diff.Diff, operationsSources *dif
 					continue
 				}
 				for mediaType, mediaTypeDiff := range responseDiff.ContentDiff.MediaTypeModified {
-					addedSource := mediaTypeSource(operationsSources, operationItem.Revision, responseDiff.Revision, mediaType)
-					removedSource := mediaTypeSource(operationsSources, operationItem.Base, responseDiff.Base, mediaType)
+					addedSource := location.MediaTypeSource(operationsSources, operationItem.Revision, responseDiff.Revision, mediaType)
+					removedSource := location.MediaTypeSource(operationsSources, operationItem.Base, responseDiff.Base, mediaType)
 
 					// Regular schema
 					if added, removed := schemaSideAddedRemoved(mediaTypeDiff.SchemaDiff); added {
diff --git a/checker/check_new_request_non_path_default_parameter.go b/checker/check_new_request_non_path_default_parameter.go
index 44c6bf67..ee26bfe1 100644
--- a/checker/check_new_request_non_path_default_parameter.go
+++ b/checker/check_new_request_non_path_default_parameter.go
@@ -3,6 +3,7 @@ package checker
 import (
 	"slices"
 
+	"github.com/oasdiff/oasdiff/checker/location"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -39,7 +40,7 @@ func NewRequestNonPathDefaultParameterCheck(diffReport *diff.Diff, operationsSou
 
 					// TODO: if base operation had this param individually (not through the path) - continue
 
-					revisionSource := parameterSource(operationsSources, operationItem, param.Value)
+					revisionSource := location.ParameterSource(operationsSources, operationItem, param.Value)
 
 					result = append(result, NewApiChange(
 						id,
diff --git a/checker/check_new_request_non_path_parameter.go b/checker/check_new_request_non_path_parameter.go
index cfc2f92e..2fefcbb5 100644
--- a/checker/check_new_request_non_path_parameter.go
+++ b/checker/check_new_request_non_path_parameter.go
@@ -1,6 +1,7 @@
 package checker
 
 import (
+	"github.com/oasdiff/oasdiff/checker/location"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -36,7 +37,7 @@ func NewRequestNonPathParameterCheck(diffReport *diff.Diff, operationsSources *d
 							if !param.Value.Required {
 								id = NewOptionalRequestParameterId
 							}
-							revisionSource := parameterSource(operationsSources, operationItem.Revision, param.Value)
+							revisionSource := location.ParameterSource(operationsSources, operationItem.Revision, param.Value)
 							result = append(result, opInfo.NewApiChange(
 								id,
 								[]any{paramLocation, paramName},
diff --git a/checker/check_new_requried_request_header_property.go b/checker/check_new_requried_request_header_property.go
index 0d7e932e..175a2179 100644
--- a/checker/check_new_requried_request_header_property.go
+++ b/checker/check_new_requried_request_header_property.go
@@ -4,6 +4,8 @@ import (
 	"slices"
 
 	"github.com/getkin/kin-openapi/openapi3"
+	"github.com/oasdiff/oasdiff/checker/location"
+	"github.com/oasdiff/oasdiff/checker/schemawalk"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -17,8 +19,8 @@ func NewRequiredRequestHeaderPropertyCheck(diffReport *diff.Diff, operationsSour
 		if p.location != "header" {
 			return
 		}
-		baseSource, revisionSource := ParameterSources(operationsSources, p.opInfo.methodDiff, p.paramDiff)
-		checkAddedPropertiesDiff(
+		baseSource, revisionSource := location.ParameterSources(operationsSources, p.opInfo.methodDiff, p.paramDiff)
+		schemawalk.AddedProperties(
 			p.paramDiff.SchemaDiff,
 			func(propertyPath string, newPropertyName string, newProperty *openapi3.Schema, parent *diff.SchemaDiff, underAllOf bool) {
 				if newProperty.ReadOnly {
@@ -30,9 +32,9 @@ func NewRequiredRequestHeaderPropertyCheck(diffReport *diff.Diff, operationsSour
 
 				result = append(result, p.opInfo.NewApiChange(
 					NewRequiredRequestHeaderPropertyId,
-					[]any{p.name, propertyFullName(propertyPath, newPropertyName)},
+					[]any{p.name, schemawalk.PropertyFullName(propertyPath, newPropertyName)},
 					"",
-				).WithDisclaimers(allOfDisclaimers(underAllOf, nil)).WithSources(baseSource, revisionSource))
+				).WithSchema(p.paramDiff.SchemaDiff, parent, schemawalk.PropertyFullName(propertyPath, newPropertyName)).WithDisclaimers(allOfDisclaimers(underAllOf, nil)).WithSources(baseSource, revisionSource))
 			})
 	})
 	return result
diff --git a/checker/check_property_stability_level.go b/checker/check_property_stability_level.go
index b0c85a75..3c2728b5 100644
--- a/checker/check_property_stability_level.go
+++ b/checker/check_property_stability_level.go
@@ -1,6 +1,8 @@
 package checker
 
 import (
+	"github.com/oasdiff/oasdiff/checker/location"
+	"github.com/oasdiff/oasdiff/checker/schemawalk"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -55,13 +57,13 @@ func checkPropertyStabilityChange(p propertyInfo, decreasedId string, increasedI
 	// property schemas, so there is no other backstop for it.
 	baseStability, err := getStabilityLevel(p.propertyDiff.Base.Extensions)
 	if err != nil {
-		baseSource := stabilityFieldSource(p.operationsSources, op, p.propertyDiff.Base.Origin)
+		baseSource := location.StabilityFieldSource(p.operationsSources, op, p.propertyDiff.Base.Origin)
 		*result = append(*result, getAPIInvalidStabilityLevel(p.config, op, p.operationsSources, p.method, p.path, err).WithSources(baseSource, nil))
 		return
 	}
 	revisionStability, err := getStabilityLevel(p.propertyDiff.Revision.Extensions)
 	if err != nil {
-		revisionSource := stabilityFieldSource(p.operationsSources, op, p.propertyDiff.Revision.Origin)
+		revisionSource := location.StabilityFieldSource(p.operationsSources, op, p.propertyDiff.Revision.Origin)
 		*result = append(*result, getAPIInvalidStabilityLevel(p.config, op, p.operationsSources, p.method, p.path, err).WithSources(nil, revisionSource))
 		return
 	}
@@ -87,12 +89,12 @@ func checkPropertyStabilityChange(p propertyInfo, decreasedId string, increasedI
 		changeId = decreasedId
 	}
 
-	baseSource := stabilityFieldSource(p.operationsSources, op, p.propertyDiff.Base.Origin)
-	revisionSource := stabilityFieldSource(p.operationsSources, op, p.propertyDiff.Revision.Origin)
+	baseSource := location.StabilityFieldSource(p.operationsSources, op, p.propertyDiff.Base.Origin)
+	revisionSource := location.StabilityFieldSource(p.operationsSources, op, p.propertyDiff.Revision.Origin)
 
 	*result = append(*result, p.newChange(
 		changeId,
-		[]any{propertyFullName(p.propertyPath, p.propertyName), baseLabel, revisionLabel},
+		[]any{schemawalk.PropertyFullName(p.propertyPath, p.propertyName), baseLabel, revisionLabel},
 		"",
 	).WithSources(baseSource, revisionSource))
 }
diff --git a/checker/check_request_body_became_enum.go b/checker/check_request_body_became_enum.go
index a6c89bb7..bf49e140 100644
--- a/checker/check_request_body_became_enum.go
+++ b/checker/check_request_body_became_enum.go
@@ -1,6 +1,7 @@
 package checker
 
 import (
+	"github.com/oasdiff/oasdiff/checker/location"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -15,7 +16,7 @@ func RequestBodyBecameEnumCheck(diffReport *diff.Diff, operationsSources *diff.O
 		if info.schemaDiff.EnumDiff == nil || !info.schemaDiff.EnumDiff.EnumAdded {
 			return
 		}
-		baseSource, revisionSource := SchemaFieldSources(operationsSources, info.operationItem, info.schemaDiff, "enum")
+		baseSource, revisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, info.schemaDiff, "enum")
 		result = append(result, info.newChange(RequestBodyBecameEnumId, nil, "").
 			WithSources(baseSource, revisionSource))
 	})
diff --git a/checker/check_request_body_enum_deleted.go b/checker/check_request_body_enum_deleted.go
index c80490f4..2cb7e303 100644
--- a/checker/check_request_body_enum_deleted.go
+++ b/checker/check_request_body_enum_deleted.go
@@ -3,6 +3,7 @@ package checker
 import (
 	"fmt"
 
+	"github.com/oasdiff/oasdiff/checker/location"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -19,7 +20,7 @@ func RequestBodyEnumValueRemovedCheck(diffReport *diff.Diff, operationsSources *
 			return
 		}
 		for _, enumVal := range enumDiff.Deleted {
-			baseSource, revisionSource := SchemaDeletedItemSources(operationsSources, info.operationItem, info.schemaDiff, "enum", fmt.Sprintf("%v", enumVal))
+			baseSource, revisionSource := location.SchemaDeletedItemSources(operationsSources, info.operationItem, info.schemaDiff, "enum", fmt.Sprintf("%v", enumVal))
 			result = append(result, info.newChange(RequestBodyEnumValueRemovedId, []any{enumVal}, "").
 				WithSources(baseSource, revisionSource))
 		}
diff --git a/checker/check_request_body_mediatype_updated.go b/checker/check_request_body_mediatype_updated.go
index d10ed2fb..0af1e3fe 100644
--- a/checker/check_request_body_mediatype_updated.go
+++ b/checker/check_request_body_mediatype_updated.go
@@ -1,6 +1,7 @@
 package checker
 
 import (
+	"github.com/oasdiff/oasdiff/checker/location"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -29,7 +30,7 @@ func RequestBodyMediaTypeChangedCheck(diffReport *diff.Diff, operationsSources *
 
 			addedMediaTypes := operationItem.RequestBodyDiff.ContentDiff.MediaTypeAdded
 			for _, mediaType := range addedMediaTypes {
-				revisionSource := requestBodyMediaTypeSource(operationsSources, operationItem.Revision, mediaType)
+				revisionSource := location.RequestBodyMediaTypeSource(operationsSources, operationItem.Revision, mediaType)
 				result = append(result, opInfo.NewApiChange(
 					RequestBodyMediaTypeAddedId,
 					[]any{mediaType},
@@ -39,7 +40,7 @@ func RequestBodyMediaTypeChangedCheck(diffReport *diff.Diff, operationsSources *
 
 			removedMediaTypes := operationItem.RequestBodyDiff.ContentDiff.MediaTypeDeleted
 			for _, mediaType := range removedMediaTypes {
-				baseSource := requestBodyMediaTypeSource(operationsSources, operationItem.Base, mediaType)
+				baseSource := location.RequestBodyMediaTypeSource(operationsSources, operationItem.Base, mediaType)
 				result = append(result, opInfo.NewApiChange(
 					RequestBodyMediaTypeRemovedId,
 					[]any{mediaType},
diff --git a/checker/check_request_body_removed.go b/checker/check_request_body_removed.go
index c470b09d..9ec3d6a4 100644
--- a/checker/check_request_body_removed.go
+++ b/checker/check_request_body_removed.go
@@ -1,6 +1,7 @@
 package checker
 
 import (
+	"github.com/oasdiff/oasdiff/checker/location"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -27,7 +28,7 @@ func RequestBodyRemovedCheck(diffReport *diff.Diff, operationsSources *diff.Oper
 			opInfo := newOpInfoFromDiff(config, operationItem, operationsSources, operation, path)
 
 			if operationItem.RequestBodyDiff.Deleted {
-				baseSource := requestBodySource(operationsSources, operationItem.Base)
+				baseSource := location.RequestBodySource(operationsSources, operationItem.Base)
 				result = append(result, opInfo.NewApiChange(
 					RequestBodyRemovedId,
 					nil,
diff --git a/checker/check_request_body_required_value_updated.go b/checker/check_request_body_required_value_updated.go
index bf87df96..0d556aeb 100644
--- a/checker/check_request_body_required_value_updated.go
+++ b/checker/check_request_body_required_value_updated.go
@@ -1,6 +1,7 @@
 package checker
 
 import (
+	"github.com/oasdiff/oasdiff/checker/location"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -34,7 +35,7 @@ func RequestBodyRequiredUpdatedCheck(diffReport *diff.Diff, operationsSources *d
 				id = RequestBodyBecameRequiredId
 			}
 
-			baseSource, revisionSource := requestBodyFieldSources(operationsSources, operationItem, "required")
+			baseSource, revisionSource := location.RequestBodyFieldSources(operationsSources, operationItem, "required")
 			result = append(result, opInfo.NewApiChange(
 				id,
 				nil,
diff --git a/checker/check_request_discriminator_updated.go b/checker/check_request_discriminator_updated.go
index 3121a0bc..8c7d5a60 100644
--- a/checker/check_request_discriminator_updated.go
+++ b/checker/check_request_discriminator_updated.go
@@ -1,6 +1,8 @@
 package checker
 
 import (
+	"github.com/oasdiff/oasdiff/checker/location"
+	"github.com/oasdiff/oasdiff/checker/schemawalk"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -23,7 +25,7 @@ func RequestDiscriminatorUpdatedCheck(diffReport *diff.Diff, operationsSources *
 	result := make(Changes, 0)
 
 	walkModifiedRequestBodySchemas(diffReport, operationsSources, config, func(info mediaTypeInfo) {
-		bodyBaseSource, bodyRevisionSource := SchemaFieldSources(operationsSources, info.operationItem, info.schemaDiff, "discriminator")
+		bodyBaseSource, bodyRevisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, info.schemaDiff, "discriminator")
 		appendBodyResultItem := func(messageId string, a ...any) {
 			result = append(result, info.newChange(messageId, a, "").
 				WithSources(bodyBaseSource, bodyRevisionSource))
@@ -35,14 +37,14 @@ func RequestDiscriminatorUpdatedCheck(diffReport *diff.Diff, operationsSources *
 			appendBodyResultItem)
 
 		info.walkProperties(func(p propertyInfo) {
-			propBaseSource, propRevisionSource := SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "discriminator")
+			propBaseSource, propRevisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "discriminator")
 			appendPropResultItem := func(messageId string, a ...any) {
 				result = append(result, p.newChange(messageId, a, "").
 					WithSources(propBaseSource, propRevisionSource))
 			}
 			processDiscriminatorDiffForRequest(
 				p.propertyDiff.DiscriminatorDiff,
-				propertyFullName(p.propertyPath, p.propertyName),
+				schemawalk.PropertyFullName(p.propertyPath, p.propertyName),
 				appendPropResultItem)
 		})
 	})
diff --git a/checker/check_request_header_property_became_enum.go b/checker/check_request_header_property_became_enum.go
index 04ebb435..20a3c78c 100644
--- a/checker/check_request_header_property_became_enum.go
+++ b/checker/check_request_header_property_became_enum.go
@@ -1,6 +1,8 @@
 package checker
 
 import (
+	"github.com/oasdiff/oasdiff/checker/location"
+	"github.com/oasdiff/oasdiff/checker/schemawalk"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -18,16 +20,16 @@ func RequestHeaderPropertyBecameEnumCheck(diffReport *diff.Diff, operationsSourc
 			return
 		}
 
-		baseSource, revisionSource := SchemaFieldSources(operationsSources, p.opInfo.methodDiff, p.paramDiff.SchemaDiff, "enum")
+		baseSource, revisionSource := location.SchemaFieldSources(operationsSources, p.opInfo.methodDiff, p.paramDiff.SchemaDiff, "enum")
 		if p.paramDiff.SchemaDiff.EnumDiff != nil && p.paramDiff.SchemaDiff.EnumDiff.EnumAdded {
 			result = append(result, p.opInfo.NewApiChange(
 				RequestHeaderPropertyBecameEnumId,
 				[]any{p.name},
 				"",
-			).WithSources(baseSource, revisionSource))
+			).WithSchema(p.paramDiff.SchemaDiff, p.paramDiff.SchemaDiff, "").WithSources(baseSource, revisionSource))
 		}
 
-		checkModifiedPropertiesDiff(
+		schemawalk.ModifiedProperties(
 			p.paramDiff.SchemaDiff,
 			func(propertyPath string, propertyName string, propertyDiff *diff.SchemaDiff, parent *diff.SchemaDiff) {
 
@@ -35,12 +37,12 @@ func RequestHeaderPropertyBecameEnumCheck(diffReport *diff.Diff, operationsSourc
 					return
 				}
 
-				propBaseSource, propRevisionSource := SchemaFieldSources(operationsSources, p.opInfo.methodDiff, propertyDiff, "enum")
+				propBaseSource, propRevisionSource := location.SchemaFieldSources(operationsSources, p.opInfo.methodDiff, propertyDiff, "enum")
 				result = append(result, p.opInfo.NewApiChange(
 					RequestHeaderPropertyBecameEnumId,
-					[]any{p.name, propertyFullName(propertyPath, propertyName)},
+					[]any{p.name, schemawalk.PropertyFullName(propertyPath, propertyName)},
 					"",
-				).WithSources(propBaseSource, propRevisionSource))
+				).WithSchema(p.paramDiff.SchemaDiff, propertyDiff, schemawalk.PropertyFullName(propertyPath, propertyName)).WithSources(propBaseSource, propRevisionSource))
 			})
 	})
 	return result
diff --git a/checker/check_request_header_property_became_required.go b/checker/check_request_header_property_became_required.go
index f44ddbc9..d46a478a 100644
--- a/checker/check_request_header_property_became_required.go
+++ b/checker/check_request_header_property_became_required.go
@@ -1,6 +1,8 @@
 package checker
 
 import (
+	"github.com/oasdiff/oasdiff/checker/location"
+	"github.com/oasdiff/oasdiff/checker/schemawalk"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -32,16 +34,16 @@ func RequestHeaderPropertyBecameRequiredCheck(diffReport *diff.Diff, operationsS
 					continue
 				}
 
-				baseSource, revisionSource := SchemaAddedItemSources(operationsSources, p.opInfo.methodDiff, p.paramDiff.SchemaDiff, "required", changedRequiredPropertyName)
+				baseSource, revisionSource := location.SchemaAddedItemSources(operationsSources, p.opInfo.methodDiff, p.paramDiff.SchemaDiff, "required", changedRequiredPropertyName)
 				result = append(result, p.opInfo.NewApiChange(
 					RequestHeaderPropertyBecameRequiredId,
 					[]any{p.name, changedRequiredPropertyName},
 					"",
-				).WithSources(baseSource, revisionSource))
+				).WithSchema(p.paramDiff.SchemaDiff, p.paramDiff.SchemaDiff, "").WithSources(baseSource, revisionSource))
 			}
 		}
 
-		checkModifiedPropertiesDiff(
+		schemawalk.ModifiedProperties(
 			p.paramDiff.SchemaDiff,
 			func(propertyPath string, propertyName string, propertyDiff *diff.SchemaDiff, parent *diff.SchemaDiff) {
 				requiredDiff := propertyDiff.RequiredDiff
@@ -55,12 +57,12 @@ func RequestHeaderPropertyBecameRequiredCheck(diffReport *diff.Diff, operationsS
 					if propertyDiff.Revision.Properties[changedRequiredPropertyName].Value.ReadOnly {
 						continue
 					}
-					propBaseSource, propRevisionSource := SchemaAddedItemSources(operationsSources, p.opInfo.methodDiff, propertyDiff, "required", changedRequiredPropertyName)
+					propBaseSource, propRevisionSource := location.SchemaAddedItemSources(operationsSources, p.opInfo.methodDiff, propertyDiff, "required", changedRequiredPropertyName)
 					result = append(result, p.opInfo.NewApiChange(
 						RequestHeaderPropertyBecameRequiredId,
-						[]any{p.name, propertyFullName(propertyPath, propertyFullName(propertyName, changedRequiredPropertyName))},
+						[]any{p.name, schemawalk.PropertyFullName(propertyPath, schemawalk.PropertyFullName(propertyName, changedRequiredPropertyName))},
 						"",
-					).WithSources(propBaseSource, propRevisionSource))
+					).WithSchema(p.paramDiff.SchemaDiff, propertyDiff, schemawalk.PropertyFullName(propertyPath, schemawalk.PropertyFullName(propertyName, changedRequiredPropertyName))).WithSources(propBaseSource, propRevisionSource))
 				}
 			})
 	})
diff --git a/checker/check_request_parameter_became_enum.go b/checker/check_request_parameter_became_enum.go
index c5ea2994..91ac5838 100644
--- a/checker/check_request_parameter_became_enum.go
+++ b/checker/check_request_parameter_became_enum.go
@@ -1,6 +1,7 @@
 package checker
 
 import (
+	"github.com/oasdiff/oasdiff/checker/location"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -14,7 +15,7 @@ func RequestParameterBecameEnumCheck(diffReport *diff.Diff, operationsSources *d
 		if p.paramDiff.SchemaDiff == nil {
 			return
 		}
-		baseSource, revisionSource := SchemaFieldSources(operationsSources, p.opInfo.methodDiff, p.paramDiff.SchemaDiff, "enum")
+		baseSource, revisionSource := location.SchemaFieldSources(operationsSources, p.opInfo.methodDiff, p.paramDiff.SchemaDiff, "enum")
 
 		if enumDiff := p.paramDiff.SchemaDiff.EnumDiff; enumDiff == nil || !enumDiff.EnumAdded {
 			return
@@ -24,7 +25,7 @@ func RequestParameterBecameEnumCheck(diffReport *diff.Diff, operationsSources *d
 			RequestParameterBecameEnumId,
 			[]any{p.location, p.name},
 			"",
-		).WithSchema(p.paramDiff.SchemaDiff).WithSources(baseSource, revisionSource))
+		).WithSchema(p.paramDiff.SchemaDiff, p.paramDiff.SchemaDiff, "").WithSources(baseSource, revisionSource))
 	})
 	return result
 }
diff --git a/checker/check_request_parameter_became_nullable.go b/checker/check_request_parameter_became_nullable.go
index 839135ab..ba9e034d 100644
--- a/checker/check_request_parameter_became_nullable.go
+++ b/checker/check_request_parameter_became_nullable.go
@@ -1,6 +1,8 @@
 package checker
 
 import (
+	"github.com/oasdiff/oasdiff/checker/location"
+	"github.com/oasdiff/oasdiff/checker/schemawalk"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -19,27 +21,27 @@ func RequestParameterBecameNullableCheck(diffReport *diff.Diff, operationsSource
 		}
 
 		if id := nullabilityChangeId(p.paramDiff.SchemaDiff, RequestParameterBecameNullableId, RequestParameterBecameNotNullableId); id != "" {
-			baseSource, revisionSource := SchemaFieldSources(operationsSources, p.opInfo.methodDiff, p.paramDiff.SchemaDiff, "nullable")
+			baseSource, revisionSource := location.SchemaFieldSources(operationsSources, p.opInfo.methodDiff, p.paramDiff.SchemaDiff, "nullable")
 			result = append(result, p.opInfo.NewApiChange(
 				id,
 				[]any{p.location, p.name},
 				"",
-			).WithSchema(p.paramDiff.SchemaDiff).WithSources(baseSource, revisionSource))
+			).WithSchema(p.paramDiff.SchemaDiff, p.paramDiff.SchemaDiff, "").WithSources(baseSource, revisionSource))
 		}
 
-		checkModifiedPropertiesDiff(
+		schemawalk.ModifiedProperties(
 			p.paramDiff.SchemaDiff,
 			func(propertyPath string, propertyName string, propertyDiff *diff.SchemaDiff, parent *diff.SchemaDiff) {
 				if propertyDiff == nil || propertyDiff.Base == nil || propertyDiff.Revision == nil {
 					return
 				}
 				if id := nullabilityChangeId(propertyDiff, RequestParameterPropertyBecameNullableId, RequestParameterPropertyBecameNotNullableId); id != "" {
-					baseSource, revisionSource := SchemaFieldSources(operationsSources, p.opInfo.methodDiff, propertyDiff, "nullable")
+					baseSource, revisionSource := location.SchemaFieldSources(operationsSources, p.opInfo.methodDiff, propertyDiff, "nullable")
 					result = append(result, p.opInfo.NewApiChange(
 						id,
-						[]any{propertyFullName(propertyPath, propertyName), p.location, p.name},
+						[]any{schemawalk.PropertyFullName(propertyPath, propertyName), p.location, p.name},
 						"",
-					).WithSchema(propertyDiff).WithSources(baseSource, revisionSource))
+					).WithSchema(p.paramDiff.SchemaDiff, propertyDiff, schemawalk.PropertyFullName(propertyPath, propertyName)).WithSources(baseSource, revisionSource))
 				}
 			})
 	})
diff --git a/checker/check_request_parameter_deprecation.go b/checker/check_request_parameter_deprecation.go
index d417a95a..e80c71ab 100644
--- a/checker/check_request_parameter_deprecation.go
+++ b/checker/check_request_parameter_deprecation.go
@@ -5,6 +5,7 @@ import (
 
 	"cloud.google.com/go/civil"
 	"github.com/getkin/kin-openapi/openapi3"
+	"github.com/oasdiff/oasdiff/checker/location"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -22,7 +23,7 @@ func RequestParameterDeprecationCheck(diffReport *diff.Diff, operationsSources *
 		if p.paramDiff.DeprecatedDiff == nil {
 			return
 		}
-		baseSource, revisionSource := SchemaFieldSources(operationsSources, p.opInfo.methodDiff, p.paramDiff.SchemaDiff, "deprecated")
+		baseSource, revisionSource := location.SchemaFieldSources(operationsSources, p.opInfo.methodDiff, p.paramDiff.SchemaDiff, "deprecated")
 
 		param := p.paramDiff.Revision
 
diff --git a/checker/check_request_parameter_enum_value_updated.go b/checker/check_request_parameter_enum_value_updated.go
index 90f219f1..6f5a13f6 100644
--- a/checker/check_request_parameter_enum_value_updated.go
+++ b/checker/check_request_parameter_enum_value_updated.go
@@ -3,6 +3,8 @@ package checker
 import (
 	"fmt"
 
+	"github.com/oasdiff/oasdiff/checker/location"
+	"github.com/oasdiff/oasdiff/checker/schemawalk"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -24,22 +26,26 @@ func RequestParameterEnumValueUpdatedCheck(diffReport *diff.Diff, operationsSour
 			p.opInfo,
 			p.paramDiff.SchemaDiff.EnumDiff,
 			p.paramDiff.SchemaDiff,
+			p.paramDiff.SchemaDiff,
+			"",
 			RequestParameterEnumValueRemovedId,
 			RequestParameterEnumValueAddedId,
 			func(enumVal any) []any { return []any{enumVal, p.location, p.name} },
 		)...)
 
-		checkModifiedPropertiesDiff(
+		schemawalk.ModifiedProperties(
 			p.paramDiff.SchemaDiff,
 			func(propertyPath string, propertyName string, propertyDiff *diff.SchemaDiff, parent *diff.SchemaDiff) {
 				result = append(result, checkParameterEnumDiff(
 					p.opInfo,
 					propertyDiff.EnumDiff,
+					p.paramDiff.SchemaDiff,
 					propertyDiff,
+					schemawalk.PropertyFullName(propertyPath, propertyName),
 					RequestParameterPropertyEnumValueRemovedId,
 					RequestParameterPropertyEnumValueAddedId,
 					func(enumVal any) []any {
-						return []any{enumVal, propertyFullName(propertyPath, propertyName), p.location, p.name}
+						return []any{enumVal, schemawalk.PropertyFullName(propertyPath, propertyName), p.location, p.name}
 					},
 				)...)
 			})
@@ -50,7 +56,9 @@ func RequestParameterEnumValueUpdatedCheck(diffReport *diff.Diff, operationsSour
 func checkParameterEnumDiff(
 	opInfo opInfo,
 	enumDiff *diff.EnumDiff,
+	root *diff.SchemaDiff,
 	schemaDiff *diff.SchemaDiff,
+	propertyPath string,
 	removedId, addedId string,
 	makeArgs func(enumVal any) []any,
 ) Changes {
@@ -60,21 +68,21 @@ func checkParameterEnumDiff(
 	}
 
 	for _, enumVal := range enumDiff.Deleted {
-		baseSource, revisionSource := SchemaDeletedItemSources(opInfo.operationsSources, opInfo.methodDiff, schemaDiff, "enum", fmt.Sprintf("%v", enumVal))
+		baseSource, revisionSource := location.SchemaDeletedItemSources(opInfo.operationsSources, opInfo.methodDiff, schemaDiff, "enum", fmt.Sprintf("%v", enumVal))
 		result = append(result, opInfo.NewApiChange(
 			removedId,
 			makeArgs(enumVal),
 			"",
-		).WithSchema(schemaDiff).WithSources(baseSource, revisionSource))
+		).WithSchema(root, schemaDiff, propertyPath).WithSources(baseSource, revisionSource))
 	}
 
 	for _, enumVal := range enumDiff.Added {
-		baseSource, revisionSource := SchemaAddedItemSources(opInfo.operationsSources, opInfo.methodDiff, schemaDiff, "enum", fmt.Sprintf("%v", enumVal))
+		baseSource, revisionSource := location.SchemaAddedItemSources(opInfo.operationsSources, opInfo.methodDiff, schemaDiff, "enum", fmt.Sprintf("%v", enumVal))
 		result = append(result, opInfo.NewApiChange(
 			addedId,
 			makeArgs(enumVal),
 			"",
-		).WithSchema(schemaDiff).WithSources(baseSource, revisionSource))
+		).WithSchema(root, schemaDiff, propertyPath).WithSources(baseSource, revisionSource))
 	}
 
 	return result
diff --git a/checker/check_request_parameter_list_of_types_changed.go b/checker/check_request_parameter_list_of_types_changed.go
index 7b39ae1a..14035d88 100644
--- a/checker/check_request_parameter_list_of_types_changed.go
+++ b/checker/check_request_parameter_list_of_types_changed.go
@@ -1,6 +1,7 @@
 package checker
 
 import (
+	"github.com/oasdiff/oasdiff/checker/schemawalk"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -29,11 +30,12 @@ func RequestParameterListOfTypesChangedCheck(diffReport *diff.Diff, operationsSo
 
 		// Check parameter properties
 		if p.paramDiff.SchemaDiff != nil {
-			checkModifiedPropertiesDiff(
+			schemawalk.ModifiedProperties(
 				p.paramDiff.SchemaDiff,
 				func(propertyPath string, propertyName string, propertyDiff *diff.SchemaDiff, parent *diff.SchemaDiff) {
 					changes := checkParameterPropertyListOfTypesChange(
 						p.opInfo,
+						p.paramDiff.SchemaDiff,
 						propertyPath,
 						propertyName,
 						propertyDiff,
diff --git a/checker/check_request_parameter_pattern_added_or_changed.go b/checker/check_request_parameter_pattern_added_or_changed.go
index 4ba6aef2..848e48cc 100644
--- a/checker/check_request_parameter_pattern_added_or_changed.go
+++ b/checker/check_request_parameter_pattern_added_or_changed.go
@@ -1,6 +1,7 @@
 package checker
 
 import (
+	"github.com/oasdiff/oasdiff/checker/location"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -19,7 +20,7 @@ func RequestParameterPatternAddedOrChangedCheck(diffReport *diff.Diff, operation
 		if p.paramDiff.SchemaDiff == nil {
 			return
 		}
-		baseSource, revisionSource := SchemaFieldSources(operationsSources, p.opInfo.methodDiff, p.paramDiff.SchemaDiff, "pattern")
+		baseSource, revisionSource := location.SchemaFieldSources(operationsSources, p.opInfo.methodDiff, p.paramDiff.SchemaDiff, "pattern")
 		patternDiff := p.paramDiff.SchemaDiff.PatternDiff
 		if patternDiff == nil {
 			return
@@ -30,13 +31,13 @@ func RequestParameterPatternAddedOrChangedCheck(diffReport *diff.Diff, operation
 				RequestParameterPatternAddedId,
 				[]any{patternDiff.To, p.location, p.name},
 				PatternAddedCommentId,
-			).WithSchema(p.paramDiff.SchemaDiff).WithSources(nil, revisionSource))
+			).WithSchema(p.paramDiff.SchemaDiff, p.paramDiff.SchemaDiff, "").WithSources(nil, revisionSource))
 		} else if patternDiff.To == "" {
 			result = append(result, p.opInfo.NewApiChange(
 				RequestParameterPatternRemovedId,
 				[]any{patternDiff.From, p.location, p.name},
 				"",
-			).WithSchema(p.paramDiff.SchemaDiff).WithSources(baseSource, nil))
+			).WithSchema(p.paramDiff.SchemaDiff, p.paramDiff.SchemaDiff, "").WithSources(baseSource, nil))
 		} else {
 			id := RequestParameterPatternChangedId
 			comment := PatternChangedCommentId
@@ -50,7 +51,7 @@ func RequestParameterPatternAddedOrChangedCheck(diffReport *diff.Diff, operation
 				id,
 				[]any{p.location, p.name, patternDiff.From, patternDiff.To},
 				comment,
-			).WithSchema(p.paramDiff.SchemaDiff).WithSources(baseSource, revisionSource))
+			).WithSchema(p.paramDiff.SchemaDiff, p.paramDiff.SchemaDiff, "").WithSources(baseSource, revisionSource))
 		}
 	})
 	return result
diff --git a/checker/check_request_parameter_removed.go b/checker/check_request_parameter_removed.go
index 7df13231..24a7c7d7 100644
--- a/checker/check_request_parameter_removed.go
+++ b/checker/check_request_parameter_removed.go
@@ -5,6 +5,7 @@ import (
 
 	"cloud.google.com/go/civil"
 	"github.com/getkin/kin-openapi/openapi3"
+	"github.com/oasdiff/oasdiff/checker/location"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -41,7 +42,7 @@ func RequestParameterRemovedCheck(diffReport *diff.Diff, operationsSources *diff
 				for _, paramName := range paramItems {
 					param := operationItem.Base.Parameters.GetByInAndName(paramLocation, paramName)
 					if change, ok := checkParameterRemoval(opInfo, param); ok {
-						baseSource := parameterSource(operationsSources, operationItem.Base, param)
+						baseSource := location.ParameterSource(operationsSources, operationItem.Base, param)
 						result = append(result, change.WithSources(baseSource, nil))
 					}
 				}
diff --git a/checker/check_request_parameter_required_value_updated.go b/checker/check_request_parameter_required_value_updated.go
index e712436c..4fca3b56 100644
--- a/checker/check_request_parameter_required_value_updated.go
+++ b/checker/check_request_parameter_required_value_updated.go
@@ -1,6 +1,7 @@
 package checker
 
 import (
+	"github.com/oasdiff/oasdiff/checker/location"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -16,7 +17,7 @@ func RequestParameterRequiredValueUpdatedCheck(diffReport *diff.Diff, operations
 		if requiredDiff == nil {
 			return
 		}
-		baseSource, revisionSource := parameterFieldSources(operationsSources, p.opInfo.methodDiff, p.paramDiff, "required")
+		baseSource, revisionSource := location.ParameterFieldSources(operationsSources, p.opInfo.methodDiff, p.paramDiff, "required")
 
 		id := RequestParameterBecomeRequiredId
 
diff --git a/checker/check_request_parameter_sunset_changed.go b/checker/check_request_parameter_sunset_changed.go
index c693fe9e..6dcf6925 100644
--- a/checker/check_request_parameter_sunset_changed.go
+++ b/checker/check_request_parameter_sunset_changed.go
@@ -5,6 +5,7 @@ import (
 	"time"
 
 	"cloud.google.com/go/civil"
+	"github.com/oasdiff/oasdiff/checker/location"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -17,7 +18,7 @@ func RequestParameterSunsetChangedCheck(diffReport *diff.Diff, operationsSources
 	result := make(Changes, 0)
 
 	walkModifiedParameters(diffReport, operationsSources, config, func(p paramInfo) {
-		baseSource, revisionSource := parameterFieldSources(operationsSources, p.opInfo.methodDiff, p.paramDiff, diff.SunsetExtension)
+		baseSource, revisionSource := location.ParameterFieldSources(operationsSources, p.opInfo.methodDiff, p.paramDiff, diff.SunsetExtension)
 
 		paramBase := p.paramDiff.Base
 		paramRevision := p.paramDiff.Revision
diff --git a/checker/check_request_parameter_x_extensible_enum_value_removed.go b/checker/check_request_parameter_x_extensible_enum_value_removed.go
index 3707e155..86bb46a6 100644
--- a/checker/check_request_parameter_x_extensible_enum_value_removed.go
+++ b/checker/check_request_parameter_x_extensible_enum_value_removed.go
@@ -3,6 +3,7 @@ package checker
 import (
 	"slices"
 
+	"github.com/oasdiff/oasdiff/checker/location"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -52,7 +53,7 @@ func RequestParameterXExtensibleEnumValueRemovedCheck(diffReport *diff.Diff, ope
 		}
 
 		for _, enumVal := range deletedVals {
-			baseSource, revisionSource := SchemaDeletedItemSources(operationsSources, p.opInfo.methodDiff, p.paramDiff.SchemaDiff, diff.XExtensibleEnumExtension, enumVal)
+			baseSource, revisionSource := location.SchemaDeletedItemSources(operationsSources, p.opInfo.methodDiff, p.paramDiff.SchemaDiff, diff.XExtensibleEnumExtension, enumVal)
 			result = append(result, p.opInfo.NewApiChange(
 				RequestParameterXExtensibleEnumValueRemovedId,
 				[]any{enumVal, p.location, p.name},
diff --git a/checker/check_request_parameters_default_value_changed.go b/checker/check_request_parameters_default_value_changed.go
index 9436bced..9dcc351d 100644
--- a/checker/check_request_parameters_default_value_changed.go
+++ b/checker/check_request_parameters_default_value_changed.go
@@ -1,6 +1,7 @@
 package checker
 
 import (
+	"github.com/oasdiff/oasdiff/checker/location"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -33,7 +34,7 @@ func RequestParameterDefaultValueChangedCheck(diffReport *diff.Diff, operationsS
 			return
 		}
 
-		baseSource, revisionSource := SchemaFieldSources(operationsSources, p.opInfo.methodDiff, p.paramDiff.SchemaDiff, "default")
+		baseSource, revisionSource := location.SchemaFieldSources(operationsSources, p.opInfo.methodDiff, p.paramDiff.SchemaDiff, "default")
 		appendResultItem := func(messageId string, a ...any) {
 			result = append(result, p.opInfo.NewApiChange(
 				messageId,
diff --git a/checker/check_request_parameters_max_items_updated.go b/checker/check_request_parameters_max_items_updated.go
index 65f962c8..bc81838a 100644
--- a/checker/check_request_parameters_max_items_updated.go
+++ b/checker/check_request_parameters_max_items_updated.go
@@ -1,6 +1,7 @@
 package checker
 
 import (
+	"github.com/oasdiff/oasdiff/checker/location"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -31,7 +32,7 @@ func RequestParameterMaxItemsUpdatedCheck(diffReport *diff.Diff, operationsSourc
 			return
 		}
 
-		baseSource, revisionSource := SchemaFieldSources(operationsSources, p.opInfo.methodDiff, p.paramDiff.SchemaDiff, "maxItems")
+		baseSource, revisionSource := location.SchemaFieldSources(operationsSources, p.opInfo.methodDiff, p.paramDiff.SchemaDiff, "maxItems")
 
 		id := RequestParameterMaxItemsDecreasedId
 		if isIncreasedValue(maxItemsDiff) {
diff --git a/checker/check_request_parameters_max_length_set.go b/checker/check_request_parameters_max_length_set.go
index ff765b28..f108755a 100644
--- a/checker/check_request_parameters_max_length_set.go
+++ b/checker/check_request_parameters_max_length_set.go
@@ -1,6 +1,7 @@
 package checker
 
 import (
+	"github.com/oasdiff/oasdiff/checker/location"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -23,7 +24,7 @@ func RequestParameterMaxLengthSetCheck(diffReport *diff.Diff, operationsSources
 			return
 		}
 
-		_, revisionSource := SchemaFieldSources(operationsSources, p.opInfo.methodDiff, p.paramDiff.SchemaDiff, "maxLength")
+		_, revisionSource := location.SchemaFieldSources(operationsSources, p.opInfo.methodDiff, p.paramDiff.SchemaDiff, "maxLength")
 		result = append(result, p.opInfo.NewApiChange(
 			RequestParameterMaxLengthSetId,
 			[]any{p.location, p.name, maxLengthDiff.To},
diff --git a/checker/check_request_parameters_max_length_updated.go b/checker/check_request_parameters_max_length_updated.go
index 93ced2a9..9a44f6a3 100644
--- a/checker/check_request_parameters_max_length_updated.go
+++ b/checker/check_request_parameters_max_length_updated.go
@@ -1,6 +1,7 @@
 package checker
 
 import (
+	"github.com/oasdiff/oasdiff/checker/location"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -29,7 +30,7 @@ func RequestParameterMaxLengthUpdatedCheck(diffReport *diff.Diff, operationsSour
 			id = RequestParameterMaxLengthIncreasedId
 		}
 
-		baseSource, revisionSource := SchemaFieldSources(operationsSources, p.opInfo.methodDiff, p.paramDiff.SchemaDiff, "maxLength")
+		baseSource, revisionSource := location.SchemaFieldSources(operationsSources, p.opInfo.methodDiff, p.paramDiff.SchemaDiff, "maxLength")
 		result = append(result, p.opInfo.NewApiChange(
 			id,
 			[]any{p.location, p.name, maxLengthDiff.From, maxLengthDiff.To},
diff --git a/checker/check_request_parameters_max_set.go b/checker/check_request_parameters_max_set.go
index e2f82342..17ae9c89 100644
--- a/checker/check_request_parameters_max_set.go
+++ b/checker/check_request_parameters_max_set.go
@@ -1,6 +1,7 @@
 package checker
 
 import (
+	"github.com/oasdiff/oasdiff/checker/location"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -27,7 +28,7 @@ func RequestParameterMaxSetCheck(diffReport *diff.Diff, operationsSources *diff.
 			if !ok {
 				continue
 			}
-			_, revisionSource := SchemaFieldSources(operationsSources, p.opInfo.methodDiff, p.paramDiff.SchemaDiff, entry.field)
+			_, revisionSource := location.SchemaFieldSources(operationsSources, p.opInfo.methodDiff, p.paramDiff.SchemaDiff, entry.field)
 			result = append(result, p.opInfo.NewApiChange(
 				entry.id,
 				[]any{p.location, p.name, value},
diff --git a/checker/check_request_parameters_max_updated.go b/checker/check_request_parameters_max_updated.go
index 527875d8..1e12f310 100644
--- a/checker/check_request_parameters_max_updated.go
+++ b/checker/check_request_parameters_max_updated.go
@@ -1,6 +1,7 @@
 package checker
 
 import (
+	"github.com/oasdiff/oasdiff/checker/location"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -38,7 +39,7 @@ func RequestParameterMaxUpdatedCheck(diffReport *diff.Diff, operationsSources *d
 			if !isDecreasedValue(entry.diff) {
 				id = entry.increasedId
 			}
-			baseSource, revisionSource := SchemaFieldSources(operationsSources, p.opInfo.methodDiff, p.paramDiff.SchemaDiff, entry.field)
+			baseSource, revisionSource := location.SchemaFieldSources(operationsSources, p.opInfo.methodDiff, p.paramDiff.SchemaDiff, entry.field)
 			result = append(result, p.opInfo.NewApiChange(
 				id,
 				[]any{p.location, p.name, entry.diff.From, entry.diff.To},
diff --git a/checker/check_request_parameters_min_items_set.go b/checker/check_request_parameters_min_items_set.go
index 33bfa55f..dbf7d2f2 100644
--- a/checker/check_request_parameters_min_items_set.go
+++ b/checker/check_request_parameters_min_items_set.go
@@ -1,6 +1,7 @@
 package checker
 
 import (
+	"github.com/oasdiff/oasdiff/checker/location"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -22,7 +23,7 @@ func RequestParameterMinItemsSetCheck(diffReport *diff.Diff, operationsSources *
 			return
 		}
 
-		_, revisionSource := SchemaFieldSources(operationsSources, p.opInfo.methodDiff, p.paramDiff.SchemaDiff, "minItems")
+		_, revisionSource := location.SchemaFieldSources(operationsSources, p.opInfo.methodDiff, p.paramDiff.SchemaDiff, "minItems")
 		result = append(result, p.opInfo.NewApiChange(
 			RequestParameterMinItemsSetId,
 			[]any{p.location, p.name, minItemsDiff.To},
diff --git a/checker/check_request_parameters_min_items_updated.go b/checker/check_request_parameters_min_items_updated.go
index 20391539..6b58e454 100644
--- a/checker/check_request_parameters_min_items_updated.go
+++ b/checker/check_request_parameters_min_items_updated.go
@@ -1,6 +1,7 @@
 package checker
 
 import (
+	"github.com/oasdiff/oasdiff/checker/location"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -24,7 +25,7 @@ func RequestParameterMinItemsUpdatedCheck(diffReport *diff.Diff, operationsSourc
 			return
 		}
 
-		baseSource, revisionSource := SchemaFieldSources(operationsSources, p.opInfo.methodDiff, p.paramDiff.SchemaDiff, "minItems")
+		baseSource, revisionSource := location.SchemaFieldSources(operationsSources, p.opInfo.methodDiff, p.paramDiff.SchemaDiff, "minItems")
 
 		id := RequestParameterMinItemsIncreasedId
 		if !isIncreasedValue(minItemsDiff) {
diff --git a/checker/check_request_parameters_min_length_updated.go b/checker/check_request_parameters_min_length_updated.go
index 52afd494..7d89bd45 100644
--- a/checker/check_request_parameters_min_length_updated.go
+++ b/checker/check_request_parameters_min_length_updated.go
@@ -1,6 +1,7 @@
 package checker
 
 import (
+	"github.com/oasdiff/oasdiff/checker/location"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -23,7 +24,7 @@ func RequestParameterMinLengthUpdatedCheck(diffReport *diff.Diff, operationsSour
 			return
 		}
 
-		baseSource, revisionSource := SchemaFieldSources(operationsSources, p.opInfo.methodDiff, p.paramDiff.SchemaDiff, "minLength")
+		baseSource, revisionSource := location.SchemaFieldSources(operationsSources, p.opInfo.methodDiff, p.paramDiff.SchemaDiff, "minLength")
 
 		id := RequestParameterMinLengthIncreasedId
 		if isDecreasedValue(minLengthDiff) {
diff --git a/checker/check_request_parameters_min_set.go b/checker/check_request_parameters_min_set.go
index e307014e..11c7064b 100644
--- a/checker/check_request_parameters_min_set.go
+++ b/checker/check_request_parameters_min_set.go
@@ -1,6 +1,7 @@
 package checker
 
 import (
+	"github.com/oasdiff/oasdiff/checker/location"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -27,7 +28,7 @@ func RequestParameterMinSetCheck(diffReport *diff.Diff, operationsSources *diff.
 			if !ok {
 				continue
 			}
-			_, revisionSource := SchemaFieldSources(operationsSources, p.opInfo.methodDiff, p.paramDiff.SchemaDiff, entry.field)
+			_, revisionSource := location.SchemaFieldSources(operationsSources, p.opInfo.methodDiff, p.paramDiff.SchemaDiff, entry.field)
 			result = append(result, p.opInfo.NewApiChange(
 				entry.id,
 				[]any{p.location, p.name, value},
diff --git a/checker/check_request_parameters_min_updated.go b/checker/check_request_parameters_min_updated.go
index c5246f32..2f4d708c 100644
--- a/checker/check_request_parameters_min_updated.go
+++ b/checker/check_request_parameters_min_updated.go
@@ -1,6 +1,7 @@
 package checker
 
 import (
+	"github.com/oasdiff/oasdiff/checker/location"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -38,7 +39,7 @@ func RequestParameterMinUpdatedCheck(diffReport *diff.Diff, operationsSources *d
 			if !isIncreasedValue(entry.diff) {
 				id = entry.decreasedId
 			}
-			baseSource, revisionSource := SchemaFieldSources(operationsSources, p.opInfo.methodDiff, p.paramDiff.SchemaDiff, entry.field)
+			baseSource, revisionSource := location.SchemaFieldSources(operationsSources, p.opInfo.methodDiff, p.paramDiff.SchemaDiff, entry.field)
 			result = append(result, p.opInfo.NewApiChange(
 				id,
 				[]any{p.location, p.name, entry.diff.From, entry.diff.To},
diff --git a/checker/check_request_parameters_type_changed.go b/checker/check_request_parameters_type_changed.go
index 56642a85..e5cbe511 100644
--- a/checker/check_request_parameters_type_changed.go
+++ b/checker/check_request_parameters_type_changed.go
@@ -2,6 +2,8 @@ package checker
 
 import (
 	"github.com/getkin/kin-openapi/openapi3"
+	"github.com/oasdiff/oasdiff/checker/location"
+	"github.com/oasdiff/oasdiff/checker/schemawalk"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -110,7 +112,7 @@ func RequestParameterTypeChangedCheck(diffReport *diff.Diff, operationsSources *
 			return
 		}
 
-		baseSource, revisionSource := SchemaFieldSources(operationsSources, p.opInfo.methodDiff, p.paramDiff.SchemaDiff, "type")
+		baseSource, revisionSource := location.SchemaFieldSources(operationsSources, p.opInfo.methodDiff, p.paramDiff.SchemaDiff, "type")
 		schemaDiff := p.paramDiff.SchemaDiff
 		typeDiff := schemaDiff.TypeDiff
 		formatDiff := schemaDiff.FormatDiff
@@ -140,14 +142,14 @@ func RequestParameterTypeChangedCheck(diffReport *diff.Diff, operationsSources *
 				id,
 				[]any{p.location, p.name, getTypeFormatDimension(schemaDiff), getBaseTypeFormat(schemaDiff), getRevisionTypeFormat(schemaDiff)},
 				comment,
-			).WithSchema(schemaDiff).WithSources(baseSource, revisionSource))
+			).WithSchema(p.paramDiff.SchemaDiff, schemaDiff, "").WithSources(baseSource, revisionSource))
 		}
 
-		checkModifiedPropertiesDiff(
+		schemawalk.ModifiedProperties(
 			schemaDiff,
 			func(propertyPath string, propertyName string, propertyDiff *diff.SchemaDiff, parent *diff.SchemaDiff) {
 
-				propBaseSource, propRevisionSource := SchemaFieldSources(operationsSources, p.opInfo.methodDiff, propertyDiff, "type")
+				propBaseSource, propRevisionSource := location.SchemaFieldSources(operationsSources, p.opInfo.methodDiff, propertyDiff, "type")
 				schemaDiff := propertyDiff
 				typeDiff := schemaDiff.TypeDiff
 				formatDiff := schemaDiff.FormatDiff
@@ -158,9 +160,9 @@ func RequestParameterTypeChangedCheck(diffReport *diff.Diff, operationsSources *
 
 					result = append(result, p.opInfo.NewApiChange(
 						id,
-						[]any{p.location, p.name, getTypeFormatDimension(schemaDiff), propertyFullName(propertyPath, propertyName), getBaseTypeFormat(schemaDiff), getRevisionTypeFormat(schemaDiff)},
+						[]any{p.location, p.name, getTypeFormatDimension(schemaDiff), schemawalk.PropertyFullName(propertyPath, propertyName), getBaseTypeFormat(schemaDiff), getRevisionTypeFormat(schemaDiff)},
 						comment,
-					).WithSchema(schemaDiff).WithSources(propBaseSource, propRevisionSource))
+					).WithSchema(p.paramDiff.SchemaDiff, schemaDiff, schemawalk.PropertyFullName(propertyPath, propertyName)).WithSources(propBaseSource, propRevisionSource))
 				}
 			})
 	})
diff --git a/checker/check_request_path_parameter_added.go b/checker/check_request_path_parameter_added.go
index 11d90e1d..d1bf9aed 100644
--- a/checker/check_request_path_parameter_added.go
+++ b/checker/check_request_path_parameter_added.go
@@ -1,6 +1,7 @@
 package checker
 
 import (
+	"github.com/oasdiff/oasdiff/checker/location"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -31,7 +32,7 @@ func NewRequestPathParameterCheck(diffReport *diff.Diff, operationsSources *diff
 					var revisionSource *Source
 					for _, param := range operationItem.Revision.Parameters {
 						if param.Value.Name == paramName && param.Value.In == paramLocation {
-							revisionSource = parameterSource(operationsSources, operationItem.Revision, param.Value)
+							revisionSource = location.ParameterSource(operationsSources, operationItem.Revision, param.Value)
 							break
 						}
 					}
diff --git a/checker/check_request_property_all_of_updated.go b/checker/check_request_property_all_of_updated.go
index 2b6a2da8..1adad651 100644
--- a/checker/check_request_property_all_of_updated.go
+++ b/checker/check_request_property_all_of_updated.go
@@ -1,6 +1,8 @@
 package checker
 
 import (
+	"github.com/oasdiff/oasdiff/checker/location"
+	"github.com/oasdiff/oasdiff/checker/schemawalk"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -22,24 +24,24 @@ func RequestPropertyAllOfUpdatedCheck(diffReport *diff.Diff, operationsSources *
 		if info.schemaDiff.AllOfDiff != nil {
 			added, annotationOnlyAdded := splitSubschemasByAnnotationOnly(info.schemaDiff.AllOfDiff.Added, info.schemaDiff.Revision.AllOf)
 			if len(added) > 0 {
-				baseSource, revisionSource := SubschemaSources(operationsSources, info.operationItem, info.schemaDiff, "allOf", -1, added[0].Index)
+				baseSource, revisionSource := location.SubschemaSources(operationsSources, info.operationItem, info.schemaDiff, "allOf", -1, added[0].Index)
 				result = append(result, info.newChange(RequestBodyAllOfAddedId, []any{added.String()}, "").
 					WithSources(baseSource, revisionSource))
 			}
 			if len(annotationOnlyAdded) > 0 {
-				baseSource, revisionSource := SubschemaSources(operationsSources, info.operationItem, info.schemaDiff, "allOf", -1, annotationOnlyAdded[0].Index)
+				baseSource, revisionSource := location.SubschemaSources(operationsSources, info.operationItem, info.schemaDiff, "allOf", -1, annotationOnlyAdded[0].Index)
 				result = append(result, info.newChange(RequestBodyAllOfAddedAnnotationOnlyId, []any{annotationOnlyAdded.String()}, "").
 					WithSources(baseSource, revisionSource))
 			}
 
 			deleted, annotationOnlyDeleted := splitSubschemasByAnnotationOnly(info.schemaDiff.AllOfDiff.Deleted, info.schemaDiff.Base.AllOf)
 			if len(deleted) > 0 {
-				baseSource, revisionSource := SubschemaSources(operationsSources, info.operationItem, info.schemaDiff, "allOf", deleted[0].Index, -1)
+				baseSource, revisionSource := location.SubschemaSources(operationsSources, info.operationItem, info.schemaDiff, "allOf", deleted[0].Index, -1)
 				result = append(result, info.newChange(RequestBodyAllOfRemovedId, []any{deleted.String()}, "").
 					WithSources(baseSource, revisionSource))
 			}
 			if len(annotationOnlyDeleted) > 0 {
-				baseSource, revisionSource := SubschemaSources(operationsSources, info.operationItem, info.schemaDiff, "allOf", annotationOnlyDeleted[0].Index, -1)
+				baseSource, revisionSource := location.SubschemaSources(operationsSources, info.operationItem, info.schemaDiff, "allOf", annotationOnlyDeleted[0].Index, -1)
 				result = append(result, info.newChange(RequestBodyAllOfRemovedAnnotationOnlyId, []any{annotationOnlyDeleted.String()}, "").
 					WithSources(baseSource, revisionSource))
 			}
@@ -49,28 +51,28 @@ func RequestPropertyAllOfUpdatedCheck(diffReport *diff.Diff, operationsSources *
 			if p.propertyDiff.AllOfDiff == nil {
 				return
 			}
-			propName := propertyFullName(p.propertyPath, p.propertyName)
+			propName := schemawalk.PropertyFullName(p.propertyPath, p.propertyName)
 
 			added, annotationOnlyAdded := splitSubschemasByAnnotationOnly(p.propertyDiff.AllOfDiff.Added, p.propertyDiff.Revision.AllOf)
 			if len(added) > 0 {
-				propBaseSource, propRevisionSource := SubschemaSources(operationsSources, info.operationItem, p.propertyDiff, "allOf", -1, added[0].Index)
+				propBaseSource, propRevisionSource := location.SubschemaSources(operationsSources, info.operationItem, p.propertyDiff, "allOf", -1, added[0].Index)
 				result = append(result, p.newChange(RequestPropertyAllOfAddedId, []any{added.String(), propName}, "").
 					WithSources(propBaseSource, propRevisionSource))
 			}
 			if len(annotationOnlyAdded) > 0 {
-				propBaseSource, propRevisionSource := SubschemaSources(operationsSources, info.operationItem, p.propertyDiff, "allOf", -1, annotationOnlyAdded[0].Index)
+				propBaseSource, propRevisionSource := location.SubschemaSources(operationsSources, info.operationItem, p.propertyDiff, "allOf", -1, annotationOnlyAdded[0].Index)
 				result = append(result, p.newChange(RequestPropertyAllOfAddedAnnotationOnlyId, []any{annotationOnlyAdded.String(), propName}, "").
 					WithSources(propBaseSource, propRevisionSource))
 			}
 
 			deleted, annotationOnlyDeleted := splitSubschemasByAnnotationOnly(p.propertyDiff.AllOfDiff.Deleted, p.propertyDiff.Base.AllOf)
 			if len(deleted) > 0 {
-				propBaseSource, propRevisionSource := SubschemaSources(operationsSources, info.operationItem, p.propertyDiff, "allOf", deleted[0].Index, -1)
+				propBaseSource, propRevisionSource := location.SubschemaSources(operationsSources, info.operationItem, p.propertyDiff, "allOf", deleted[0].Index, -1)
 				result = append(result, p.newChange(RequestPropertyAllOfRemovedId, []any{deleted.String(), propName}, "").
 					WithSources(propBaseSource, propRevisionSource))
 			}
 			if len(annotationOnlyDeleted) > 0 {
-				propBaseSource, propRevisionSource := SubschemaSources(operationsSources, info.operationItem, p.propertyDiff, "allOf", annotationOnlyDeleted[0].Index, -1)
+				propBaseSource, propRevisionSource := location.SubschemaSources(operationsSources, info.operationItem, p.propertyDiff, "allOf", annotationOnlyDeleted[0].Index, -1)
 				result = append(result, p.newChange(RequestPropertyAllOfRemovedAnnotationOnlyId, []any{annotationOnlyDeleted.String(), propName}, "").
 					WithSources(propBaseSource, propRevisionSource))
 			}
diff --git a/checker/check_request_property_any_of_updated.go b/checker/check_request_property_any_of_updated.go
index d321081a..1a32678b 100644
--- a/checker/check_request_property_any_of_updated.go
+++ b/checker/check_request_property_any_of_updated.go
@@ -1,6 +1,10 @@
 package checker
 
-import "github.com/oasdiff/oasdiff/diff"
+import (
+	"github.com/oasdiff/oasdiff/checker/location"
+	"github.com/oasdiff/oasdiff/checker/schemawalk"
+	"github.com/oasdiff/oasdiff/diff"
+)
 
 const (
 	RequestBodyAnyOfAddedId       = "request-body-any-of-added"
@@ -15,12 +19,12 @@ func RequestPropertyAnyOfUpdatedCheck(diffReport *diff.Diff, operationsSources *
 	walkModifiedRequestBodySchemas(diffReport, operationsSources, config, func(info mediaTypeInfo) {
 		if info.schemaDiff.AnyOfDiff != nil {
 			if added := info.schemaDiff.AnyOfDiff.Added; len(added) > 0 {
-				baseSource, revisionSource := SubschemaSources(operationsSources, info.operationItem, info.schemaDiff, "anyOf", -1, added[0].Index)
+				baseSource, revisionSource := location.SubschemaSources(operationsSources, info.operationItem, info.schemaDiff, "anyOf", -1, added[0].Index)
 				result = append(result, info.newChange(RequestBodyAnyOfAddedId, []any{added.String()}, "").
 					WithSources(baseSource, revisionSource))
 			}
 			if deleted := info.schemaDiff.AnyOfDiff.Deleted; len(deleted) > 0 {
-				baseSource, revisionSource := SubschemaSources(operationsSources, info.operationItem, info.schemaDiff, "anyOf", deleted[0].Index, -1)
+				baseSource, revisionSource := location.SubschemaSources(operationsSources, info.operationItem, info.schemaDiff, "anyOf", deleted[0].Index, -1)
 				result = append(result, info.newChange(RequestBodyAnyOfRemovedId, []any{deleted.String()}, "").
 					WithSources(baseSource, revisionSource))
 			}
@@ -30,15 +34,15 @@ func RequestPropertyAnyOfUpdatedCheck(diffReport *diff.Diff, operationsSources *
 			if p.propertyDiff.AnyOfDiff == nil {
 				return
 			}
-			propName := propertyFullName(p.propertyPath, p.propertyName)
+			propName := schemawalk.PropertyFullName(p.propertyPath, p.propertyName)
 
 			if added := p.propertyDiff.AnyOfDiff.Added; len(added) > 0 {
-				propBaseSource, propRevisionSource := SubschemaSources(operationsSources, info.operationItem, p.propertyDiff, "anyOf", -1, added[0].Index)
+				propBaseSource, propRevisionSource := location.SubschemaSources(operationsSources, info.operationItem, p.propertyDiff, "anyOf", -1, added[0].Index)
 				result = append(result, p.newChange(RequestPropertyAnyOfAddedId, []any{added.String(), propName}, "").
 					WithSources(propBaseSource, propRevisionSource))
 			}
 			if deleted := p.propertyDiff.AnyOfDiff.Deleted; len(deleted) > 0 {
-				propBaseSource, propRevisionSource := SubschemaSources(operationsSources, info.operationItem, p.propertyDiff, "anyOf", deleted[0].Index, -1)
+				propBaseSource, propRevisionSource := location.SubschemaSources(operationsSources, info.operationItem, p.propertyDiff, "anyOf", deleted[0].Index, -1)
 				result = append(result, p.newChange(RequestPropertyAnyOfRemovedId, []any{deleted.String(), propName}, "").
 					WithSources(propBaseSource, propRevisionSource))
 			}
diff --git a/checker/check_request_property_any_of_updated_test.go b/checker/check_request_property_any_of_updated_test.go
index ad676a58..2eee53d6 100644
--- a/checker/check_request_property_any_of_updated_test.go
+++ b/checker/check_request_property_any_of_updated_test.go
@@ -228,3 +228,27 @@ func TestRequestPropertyAnyOfNoSchemaDiff(t *testing.T) {
 	errs := checker.RequestPropertyAnyOfUpdatedCheck(d, osm, config)
 	require.Len(t, errs, 0)
 }
+
+// The same anyOf change in two media types is reported in the same order on
+// every run.
+func TestRequestBodyAnyOfMultiMediaTypeOrderIsStable(t *testing.T) {
+	s1, err := open("../data/checker/request_body_any_of_media_type_base.yaml")
+	require.NoError(t, err)
+	s2, err := open("../data/checker/request_body_any_of_media_type_revision.yaml")
+	require.NoError(t, err)
+
+	details := func() []string {
+		d, osm, err := diff.GetWithOperationsSourcesMap(diff.NewConfig(), s1, s2)
+		require.NoError(t, err)
+		var result []string
+		for _, change := range checker.CheckBackwardCompatibilityUntilLevel(singleCheckConfig(checker.RequestPropertyAnyOfUpdatedCheck), d, osm, checker.INFO) {
+			result = append(result, change.GetId()+" "+change.(checker.ApiChange).Details)
+		}
+		return result
+	}
+
+	first := details()
+	for range 20 {
+		require.Equal(t, first, details())
+	}
+}
diff --git a/checker/check_request_property_became_enum.go b/checker/check_request_property_became_enum.go
index 0741cbb9..c08cf78a 100644
--- a/checker/check_request_property_became_enum.go
+++ b/checker/check_request_property_became_enum.go
@@ -1,6 +1,8 @@
 package checker
 
 import (
+	"github.com/oasdiff/oasdiff/checker/location"
+	"github.com/oasdiff/oasdiff/checker/schemawalk"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -17,10 +19,10 @@ func RequestPropertyBecameEnumCheck(diffReport *diff.Diff, operationsSources *di
 				return
 			}
 
-			propBaseSource, propRevisionSource := SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "enum")
+			propBaseSource, propRevisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "enum")
 			result = append(result, p.newChange(
 				RequestPropertyBecameEnumId,
-				[]any{propertyFullName(p.propertyPath, p.propertyName)},
+				[]any{schemawalk.PropertyFullName(p.propertyPath, p.propertyName)},
 				"",
 			).WithSources(propBaseSource, propRevisionSource))
 		})
diff --git a/checker/check_request_property_became_not_nuallable.go b/checker/check_request_property_became_not_nuallable.go
index 0573550e..d9a038c2 100644
--- a/checker/check_request_property_became_not_nuallable.go
+++ b/checker/check_request_property_became_not_nuallable.go
@@ -1,6 +1,8 @@
 package checker
 
 import (
+	"github.com/oasdiff/oasdiff/checker/location"
+	"github.com/oasdiff/oasdiff/checker/schemawalk"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -16,15 +18,15 @@ func RequestPropertyBecameNotNullableCheck(diffReport *diff.Diff, operationsSour
 
 	walkModifiedRequestBodySchemas(diffReport, operationsSources, config, func(info mediaTypeInfo) {
 		if id := nullabilityChangeId(info.schemaDiff, RequestBodyBecomeNullableId, RequestBodyBecomeNotNullableId); id != "" {
-			baseSource, revisionSource := SchemaFieldSources(operationsSources, info.operationItem, info.schemaDiff, "nullable")
+			baseSource, revisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, info.schemaDiff, "nullable")
 			result = append(result, info.newChange(id, nil, "").
 				WithSources(baseSource, revisionSource))
 		}
 
 		info.walkProperties(func(p propertyInfo) {
 			if id := nullabilityChangeId(p.propertyDiff, RequestPropertyBecomeNullableId, RequestPropertyBecomeNotNullableId); id != "" {
-				propBaseSource, propRevisionSource := SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "nullable")
-				result = append(result, p.newChange(id, []any{propertyFullName(p.propertyPath, p.propertyName)}, "").
+				propBaseSource, propRevisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "nullable")
+				result = append(result, p.newChange(id, []any{schemawalk.PropertyFullName(p.propertyPath, p.propertyName)}, "").
 					WithSources(propBaseSource, propRevisionSource))
 			}
 		})
diff --git a/checker/check_request_property_const_changed.go b/checker/check_request_property_const_changed.go
index febc51fe..eb0e1042 100644
--- a/checker/check_request_property_const_changed.go
+++ b/checker/check_request_property_const_changed.go
@@ -1,6 +1,7 @@
 package checker
 
 import (
+	"github.com/oasdiff/oasdiff/checker/location"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -19,7 +20,7 @@ func RequestPropertyConstChangedCheck(diffReport *diff.Diff, operationsSources *
 	walkModifiedRequestBodySchemas(diffReport, operationsSources, config, func(info mediaTypeInfo) {
 		if info.schemaDiff.ConstDiff != nil {
 			constDiff := info.schemaDiff.ConstDiff
-			baseSource, revisionSource := SchemaFieldSources(operationsSources, info.operationItem, info.schemaDiff, "const")
+			baseSource, revisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, info.schemaDiff, "const")
 
 			if constDiff.From == nil {
 				result = append(result, info.newChange(
@@ -48,7 +49,7 @@ func RequestPropertyConstChangedCheck(diffReport *diff.Diff, operationsSources *
 			}
 
 			constDiff := p.propertyDiff.ConstDiff
-			propBaseSource, propRevisionSource := SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "const")
+			propBaseSource, propRevisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "const")
 
 			if constDiff.From == nil {
 				result = append(result, p.newChange(
diff --git a/checker/check_request_property_contains_updated.go b/checker/check_request_property_contains_updated.go
index ea994203..c8976ba3 100644
--- a/checker/check_request_property_contains_updated.go
+++ b/checker/check_request_property_contains_updated.go
@@ -1,6 +1,8 @@
 package checker
 
 import (
+	"github.com/oasdiff/oasdiff/checker/location"
+	"github.com/oasdiff/oasdiff/checker/schemawalk"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -24,7 +26,7 @@ func RequestPropertyContainsUpdatedCheck(diffReport *diff.Diff, operationsSource
 
 	walkModifiedRequestBodySchemas(diffReport, operationsSources, config, func(info mediaTypeInfo) {
 		if containsDiff := info.schemaDiff.ContainsDiff; containsDiff != nil {
-			baseSource, revisionSource := SchemaFieldSources(operationsSources, info.operationItem, info.schemaDiff, "contains")
+			baseSource, revisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, info.schemaDiff, "contains")
 			if containsDiff.SchemaAdded {
 				result = append(result, info.newChange(RequestBodyContainsAddedId, nil, "").
 					WithSources(nil, revisionSource))
@@ -36,7 +38,7 @@ func RequestPropertyContainsUpdatedCheck(diffReport *diff.Diff, operationsSource
 		}
 
 		if d := info.schemaDiff.MinContainsDiff; d != nil && d.From != nil && d.To != nil {
-			baseSource, revisionSource := SchemaFieldSources(operationsSources, info.operationItem, info.schemaDiff, "minContains")
+			baseSource, revisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, info.schemaDiff, "minContains")
 			if isIncreasedValue(d) {
 				result = append(result, info.newChange(RequestBodyMinContainsIncreasedId, []any{d.From, d.To}, "").
 					WithSources(baseSource, revisionSource))
@@ -48,7 +50,7 @@ func RequestPropertyContainsUpdatedCheck(diffReport *diff.Diff, operationsSource
 		}
 
 		if d := info.schemaDiff.MaxContainsDiff; d != nil && d.From != nil && d.To != nil {
-			baseSource, revisionSource := SchemaFieldSources(operationsSources, info.operationItem, info.schemaDiff, "maxContains")
+			baseSource, revisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, info.schemaDiff, "maxContains")
 			if isIncreasedValue(d) {
 				result = append(result, info.newChange(RequestBodyMaxContainsIncreasedId, []any{d.From, d.To}, "").
 					WithSources(baseSource, revisionSource))
@@ -60,10 +62,10 @@ func RequestPropertyContainsUpdatedCheck(diffReport *diff.Diff, operationsSource
 		}
 
 		info.walkProperties(func(p propertyInfo) {
-			propName := propertyFullName(p.propertyPath, p.propertyName)
+			propName := schemawalk.PropertyFullName(p.propertyPath, p.propertyName)
 
 			if containsDiff := p.propertyDiff.ContainsDiff; containsDiff != nil {
-				propBaseSource, propRevisionSource := SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "contains")
+				propBaseSource, propRevisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "contains")
 				if containsDiff.SchemaAdded {
 					result = append(result, p.newChange(RequestPropertyContainsAddedId, []any{propName}, "").
 						WithSources(nil, propRevisionSource))
@@ -75,7 +77,7 @@ func RequestPropertyContainsUpdatedCheck(diffReport *diff.Diff, operationsSource
 			}
 
 			if d := p.propertyDiff.MinContainsDiff; d != nil && d.From != nil && d.To != nil {
-				propBaseSource, propRevisionSource := SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "minContains")
+				propBaseSource, propRevisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "minContains")
 				if isIncreasedValue(d) {
 					result = append(result, p.newChange(RequestPropertyMinContainsIncreasedId, []any{propName, d.From, d.To}, "").
 						WithSources(propBaseSource, propRevisionSource))
@@ -87,7 +89,7 @@ func RequestPropertyContainsUpdatedCheck(diffReport *diff.Diff, operationsSource
 			}
 
 			if d := p.propertyDiff.MaxContainsDiff; d != nil && d.From != nil && d.To != nil {
-				propBaseSource, propRevisionSource := SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "maxContains")
+				propBaseSource, propRevisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "maxContains")
 				if isIncreasedValue(d) {
 					result = append(result, p.newChange(RequestPropertyMaxContainsIncreasedId, []any{propName, d.From, d.To}, "").
 						WithSources(propBaseSource, propRevisionSource))
diff --git a/checker/check_request_property_content_updated.go b/checker/check_request_property_content_updated.go
index b6e229d5..c88e347c 100644
--- a/checker/check_request_property_content_updated.go
+++ b/checker/check_request_property_content_updated.go
@@ -1,6 +1,8 @@
 package checker
 
 import (
+	"github.com/oasdiff/oasdiff/checker/location"
+	"github.com/oasdiff/oasdiff/checker/schemawalk"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -21,7 +23,7 @@ func RequestPropertyContentUpdatedCheck(diffReport *diff.Diff, operationsSources
 
 	walkModifiedRequestBodySchemas(diffReport, operationsSources, config, func(info mediaTypeInfo) {
 		if info.schemaDiff.ContentSchemaDiff != nil {
-			baseSource, revisionSource := SchemaFieldSources(operationsSources, info.operationItem, info.schemaDiff, "contentSchema")
+			baseSource, revisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, info.schemaDiff, "contentSchema")
 			if info.schemaDiff.ContentSchemaDiff.SchemaAdded {
 				result = append(result, info.newChange(RequestBodyContentSchemaAddedId, nil, "").
 					WithSources(nil, revisionSource))
@@ -33,24 +35,24 @@ func RequestPropertyContentUpdatedCheck(diffReport *diff.Diff, operationsSources
 		}
 
 		if info.schemaDiff.ContentMediaTypeDiff != nil {
-			baseSource, revisionSource := SchemaFieldSources(operationsSources, info.operationItem, info.schemaDiff, "contentMediaType")
+			baseSource, revisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, info.schemaDiff, "contentMediaType")
 			d := info.schemaDiff.ContentMediaTypeDiff
 			result = append(result, info.newChange(RequestBodyContentMediaTypeChangedId, []any{d.From, d.To}, "").
 				WithSources(baseSource, revisionSource))
 		}
 
 		if info.schemaDiff.ContentEncodingDiff != nil {
-			baseSource, revisionSource := SchemaFieldSources(operationsSources, info.operationItem, info.schemaDiff, "contentEncoding")
+			baseSource, revisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, info.schemaDiff, "contentEncoding")
 			d := info.schemaDiff.ContentEncodingDiff
 			result = append(result, info.newChange(RequestBodyContentEncodingChangedId, []any{d.From, d.To}, "").
 				WithSources(baseSource, revisionSource))
 		}
 
 		info.walkProperties(func(p propertyInfo) {
-			propName := propertyFullName(p.propertyPath, p.propertyName)
+			propName := schemawalk.PropertyFullName(p.propertyPath, p.propertyName)
 
 			if p.propertyDiff.ContentSchemaDiff != nil {
-				propBaseSource, propRevisionSource := SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "contentSchema")
+				propBaseSource, propRevisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "contentSchema")
 				if p.propertyDiff.ContentSchemaDiff.SchemaAdded {
 					result = append(result, p.newChange(RequestPropertyContentSchemaAddedId, []any{propName}, "").
 						WithSources(nil, propRevisionSource))
@@ -62,14 +64,14 @@ func RequestPropertyContentUpdatedCheck(diffReport *diff.Diff, operationsSources
 			}
 
 			if p.propertyDiff.ContentMediaTypeDiff != nil {
-				propBaseSource, propRevisionSource := SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "contentMediaType")
+				propBaseSource, propRevisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "contentMediaType")
 				d := p.propertyDiff.ContentMediaTypeDiff
 				result = append(result, p.newChange(RequestPropertyContentMediaTypeChangedId, []any{propName, d.From, d.To}, "").
 					WithSources(propBaseSource, propRevisionSource))
 			}
 
 			if p.propertyDiff.ContentEncodingDiff != nil {
-				propBaseSource, propRevisionSource := SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "contentEncoding")
+				propBaseSource, propRevisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "contentEncoding")
 				d := p.propertyDiff.ContentEncodingDiff
 				result = append(result, p.newChange(RequestPropertyContentEncodingChangedId, []any{propName, d.From, d.To}, "").
 					WithSources(propBaseSource, propRevisionSource))
diff --git a/checker/check_request_property_default_value_changed.go b/checker/check_request_property_default_value_changed.go
index 3857d4c9..85c2c0cd 100644
--- a/checker/check_request_property_default_value_changed.go
+++ b/checker/check_request_property_default_value_changed.go
@@ -1,6 +1,7 @@
 package checker
 
 import (
+	"github.com/oasdiff/oasdiff/checker/location"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -19,7 +20,7 @@ func RequestPropertyDefaultValueChangedCheck(diffReport *diff.Diff, operationsSo
 	walkModifiedRequestBodySchemas(diffReport, operationsSources, config, func(info mediaTypeInfo) {
 		if info.schemaDiff.DefaultDiff != nil {
 			defaultValueDiff := info.schemaDiff.DefaultDiff
-			baseSource, revisionSource := SchemaFieldSources(operationsSources, info.operationItem, info.schemaDiff, "default")
+			baseSource, revisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, info.schemaDiff, "default")
 			append1 := func(messageId string, a ...any) {
 				result = append(result, info.newChange(messageId, a, "").WithSources(baseSource, revisionSource))
 			}
@@ -38,7 +39,7 @@ func RequestPropertyDefaultValueChangedCheck(diffReport *diff.Diff, operationsSo
 			}
 
 			defaultValueDiff := p.propertyDiff.DefaultDiff
-			propBaseSource, propRevisionSource := SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "default")
+			propBaseSource, propRevisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "default")
 			appendProp := func(messageId string, a ...any) {
 				result = append(result, p.newChange(messageId, a, "").WithSources(propBaseSource, propRevisionSource))
 			}
diff --git a/checker/check_request_property_dependent_required_changed.go b/checker/check_request_property_dependent_required_changed.go
index 5210d073..db82b894 100644
--- a/checker/check_request_property_dependent_required_changed.go
+++ b/checker/check_request_property_dependent_required_changed.go
@@ -3,6 +3,8 @@ package checker
 import (
 	"strings"
 
+	"github.com/oasdiff/oasdiff/checker/location"
+	"github.com/oasdiff/oasdiff/checker/schemawalk"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -21,7 +23,7 @@ func RequestPropertyDependentRequiredChangedCheck(diffReport *diff.Diff, operati
 	walkModifiedRequestBodySchemas(diffReport, operationsSources, config, func(info mediaTypeInfo) {
 		if info.schemaDiff.DependentRequiredDiff != nil {
 			depReqDiff := info.schemaDiff.DependentRequiredDiff
-			baseSource, revisionSource := SchemaFieldSources(operationsSources, info.operationItem, info.schemaDiff, "dependentRequired")
+			baseSource, revisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, info.schemaDiff, "dependentRequired")
 			for key, values := range depReqDiff.Added {
 				result = append(result, info.newChange(
 					RequestBodyDependentRequiredAddedId,
@@ -50,8 +52,8 @@ func RequestPropertyDependentRequiredChangedCheck(diffReport *diff.Diff, operati
 				return
 			}
 			depReqDiff := p.propertyDiff.DependentRequiredDiff
-			propName := propertyFullName(p.propertyPath, p.propertyName)
-			propBaseSource, propRevisionSource := SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "dependentRequired")
+			propName := schemawalk.PropertyFullName(p.propertyPath, p.propertyName)
+			propBaseSource, propRevisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "dependentRequired")
 			for key, values := range depReqDiff.Added {
 				result = append(result, p.newChange(
 					RequestPropertyDependentRequiredAddedId,
diff --git a/checker/check_request_property_dependent_schemas_updated.go b/checker/check_request_property_dependent_schemas_updated.go
index d5772b34..a9eb97f6 100644
--- a/checker/check_request_property_dependent_schemas_updated.go
+++ b/checker/check_request_property_dependent_schemas_updated.go
@@ -1,6 +1,8 @@
 package checker
 
 import (
+	"github.com/oasdiff/oasdiff/checker/location"
+	"github.com/oasdiff/oasdiff/checker/schemawalk"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -18,12 +20,12 @@ func RequestPropertyDependentSchemasUpdatedCheck(diffReport *diff.Diff, operatio
 		if info.schemaDiff.DependentSchemasDiff != nil {
 			depSchemasDiff := info.schemaDiff.DependentSchemasDiff
 			for _, name := range depSchemasDiff.Added {
-				revisionSource := schemaMapItemSource(operationsSources, info.operationItem.Revision, depSchemasDiff.Revision, name)
+				revisionSource := location.SchemaMapItemSource(operationsSources, info.operationItem.Revision, depSchemasDiff.Revision, name)
 				result = append(result, info.newChange(RequestBodyDependentSchemaAddedId, []any{name}, "").
 					WithSources(nil, revisionSource))
 			}
 			for _, name := range depSchemasDiff.Deleted {
-				baseSource := schemaMapItemSource(operationsSources, info.operationItem.Base, depSchemasDiff.Base, name)
+				baseSource := location.SchemaMapItemSource(operationsSources, info.operationItem.Base, depSchemasDiff.Base, name)
 				result = append(result, info.newChange(RequestBodyDependentSchemaRemovedId, []any{name}, "").
 					WithSources(baseSource, nil))
 			}
@@ -33,15 +35,15 @@ func RequestPropertyDependentSchemasUpdatedCheck(diffReport *diff.Diff, operatio
 			if p.propertyDiff.DependentSchemasDiff == nil {
 				return
 			}
-			propName := propertyFullName(p.propertyPath, p.propertyName)
+			propName := schemawalk.PropertyFullName(p.propertyPath, p.propertyName)
 			depSchemasDiff := p.propertyDiff.DependentSchemasDiff
 			for _, name := range depSchemasDiff.Added {
-				revisionSource := schemaMapItemSource(operationsSources, info.operationItem.Revision, depSchemasDiff.Revision, name)
+				revisionSource := location.SchemaMapItemSource(operationsSources, info.operationItem.Revision, depSchemasDiff.Revision, name)
 				result = append(result, p.newChange(RequestPropertyDependentSchemaAddedId, []any{name, propName}, "").
 					WithSources(nil, revisionSource))
 			}
 			for _, name := range depSchemasDiff.Deleted {
-				baseSource := schemaMapItemSource(operationsSources, info.operationItem.Base, depSchemasDiff.Base, name)
+				baseSource := location.SchemaMapItemSource(operationsSources, info.operationItem.Base, depSchemasDiff.Base, name)
 				result = append(result, p.newChange(RequestPropertyDependentSchemaRemovedId, []any{name, propName}, "").
 					WithSources(baseSource, nil))
 			}
diff --git a/checker/check_request_property_deprecation.go b/checker/check_request_property_deprecation.go
index 33b81b0e..2184a1f5 100644
--- a/checker/check_request_property_deprecation.go
+++ b/checker/check_request_property_deprecation.go
@@ -4,6 +4,8 @@ import (
 	"time"
 
 	"cloud.google.com/go/civil"
+	"github.com/oasdiff/oasdiff/checker/location"
+	"github.com/oasdiff/oasdiff/checker/schemawalk"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -37,8 +39,8 @@ func RequestPropertyDeprecationCheck(diffReport *diff.Diff, operationsSources *d
 				return
 			}
 
-			propName := propertyFullName(p.propertyPath, p.propertyName)
-			propBaseSource, propRevisionSource := SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "deprecated")
+			propName := schemawalk.PropertyFullName(p.propertyPath, p.propertyName)
+			propBaseSource, propRevisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "deprecated")
 
 			// Check if property was reactivated (un-deprecated)
 			if p.propertyDiff.DeprecatedDiff.To == nil || p.propertyDiff.DeprecatedDiff.To == false {
diff --git a/checker/check_request_property_enum_value_updated.go b/checker/check_request_property_enum_value_updated.go
index 9be1d4bc..3787f81c 100644
--- a/checker/check_request_property_enum_value_updated.go
+++ b/checker/check_request_property_enum_value_updated.go
@@ -3,6 +3,8 @@ package checker
 import (
 	"fmt"
 
+	"github.com/oasdiff/oasdiff/checker/location"
+	"github.com/oasdiff/oasdiff/checker/schemawalk"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -22,10 +24,10 @@ func RequestPropertyEnumValueUpdatedCheck(diffReport *diff.Diff, operationsSourc
 				return
 			}
 
-			propName := propertyFullName(p.propertyPath, p.propertyName)
+			propName := schemawalk.PropertyFullName(p.propertyPath, p.propertyName)
 
 			for _, enumVal := range enumDiff.Deleted {
-				baseSource, revisionSource := SchemaDeletedItemSources(operationsSources, info.operationItem, p.propertyDiff, "enum", fmt.Sprintf("%v", enumVal))
+				baseSource, revisionSource := location.SchemaDeletedItemSources(operationsSources, info.operationItem, p.propertyDiff, "enum", fmt.Sprintf("%v", enumVal))
 
 				id := RequestPropertyEnumValueRemovedId
 				if p.propertyDiff.Revision.ReadOnly {
@@ -40,7 +42,7 @@ func RequestPropertyEnumValueUpdatedCheck(diffReport *diff.Diff, operationsSourc
 			}
 
 			for _, enumVal := range enumDiff.Added {
-				baseSource, revisionSource := SchemaAddedItemSources(operationsSources, info.operationItem, p.propertyDiff, "enum", fmt.Sprintf("%v", enumVal))
+				baseSource, revisionSource := location.SchemaAddedItemSources(operationsSources, info.operationItem, p.propertyDiff, "enum", fmt.Sprintf("%v", enumVal))
 				result = append(result, p.newChange(
 					RequestPropertyEnumValueAddedId,
 					[]any{enumVal, propName},
diff --git a/checker/check_request_property_if_updated.go b/checker/check_request_property_if_updated.go
index 5a536853..238dc89d 100644
--- a/checker/check_request_property_if_updated.go
+++ b/checker/check_request_property_if_updated.go
@@ -1,6 +1,8 @@
 package checker
 
 import (
+	"github.com/oasdiff/oasdiff/checker/location"
+	"github.com/oasdiff/oasdiff/checker/schemawalk"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -37,7 +39,7 @@ func RequestPropertyIfUpdatedCheck(diffReport *diff.Diff, operationsSources *dif
 			if entry.schemaDiff == nil {
 				continue
 			}
-			baseSource, revisionSource := SchemaFieldSources(operationsSources, info.operationItem, info.schemaDiff, entry.field)
+			baseSource, revisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, info.schemaDiff, entry.field)
 			if entry.schemaDiff.SchemaAdded {
 				result = append(result, info.newChange(entry.addedId, nil, "").
 					WithSources(nil, revisionSource))
@@ -49,7 +51,7 @@ func RequestPropertyIfUpdatedCheck(diffReport *diff.Diff, operationsSources *dif
 		}
 
 		info.walkProperties(func(p propertyInfo) {
-			propName := propertyFullName(p.propertyPath, p.propertyName)
+			propName := schemawalk.PropertyFullName(p.propertyPath, p.propertyName)
 
 			for _, entry := range []struct {
 				schemaDiff *diff.SchemaDiff
@@ -64,7 +66,7 @@ func RequestPropertyIfUpdatedCheck(diffReport *diff.Diff, operationsSources *dif
 				if entry.schemaDiff == nil {
 					continue
 				}
-				propBaseSource, propRevisionSource := SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, entry.field)
+				propBaseSource, propRevisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, entry.field)
 				if entry.schemaDiff.SchemaAdded {
 					result = append(result, p.newChange(entry.addedId, []any{propName}, "").
 						WithSources(nil, propRevisionSource))
diff --git a/checker/check_request_property_list_of_types_changed.go b/checker/check_request_property_list_of_types_changed.go
index f7094897..71d66466 100644
--- a/checker/check_request_property_list_of_types_changed.go
+++ b/checker/check_request_property_list_of_types_changed.go
@@ -33,6 +33,7 @@ func RequestPropertyListOfTypesChangedCheck(diffReport *diff.Diff, operationsSou
 			}
 			result = append(result, checkPropertyListOfTypesChange(
 				opInfo,
+				p.schemaDiff,
 				p.propertyPath,
 				p.propertyName,
 				p.propertyDiff,
diff --git a/checker/check_request_property_max_items_set.go b/checker/check_request_property_max_items_set.go
index a244b974..e97d7fc8 100644
--- a/checker/check_request_property_max_items_set.go
+++ b/checker/check_request_property_max_items_set.go
@@ -1,6 +1,8 @@
 package checker
 
 import (
+	"github.com/oasdiff/oasdiff/checker/location"
+	"github.com/oasdiff/oasdiff/checker/schemawalk"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -15,7 +17,7 @@ func RequestPropertyMaxItemsSetCheck(diffReport *diff.Diff, operationsSources *d
 	walkModifiedRequestBodySchemas(diffReport, operationsSources, config, func(info mediaTypeInfo) {
 		if maxItemsDiff := info.schemaDiff.MaxItemsDiff; maxItemsDiff != nil &&
 			maxItemsDiff.From == nil && maxItemsDiff.To != nil {
-			_, revisionSource := SchemaFieldSources(operationsSources, info.operationItem, info.schemaDiff, "maxItems")
+			_, revisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, info.schemaDiff, "maxItems")
 			result = append(result, info.newChange(
 				RequestBodyMaxItemsSetId,
 				[]any{maxItemsDiff.To},
@@ -29,10 +31,10 @@ func RequestPropertyMaxItemsSetCheck(diffReport *diff.Diff, operationsSources *d
 				return
 			}
 
-			_, propRevisionSource := SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "maxItems")
+			_, propRevisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "maxItems")
 			result = append(result, p.newChange(
 				RequestPropertyMaxItemsSetId,
-				[]any{propertyFullName(p.propertyPath, p.propertyName), maxItemsDiff.To},
+				[]any{schemawalk.PropertyFullName(p.propertyPath, p.propertyName), maxItemsDiff.To},
 				boundSetComment,
 			).WithSources(nil, propRevisionSource))
 		})
diff --git a/checker/check_request_property_max_items_updated.go b/checker/check_request_property_max_items_updated.go
index 1ca5c54f..5aa3c36d 100644
--- a/checker/check_request_property_max_items_updated.go
+++ b/checker/check_request_property_max_items_updated.go
@@ -1,6 +1,8 @@
 package checker
 
 import (
+	"github.com/oasdiff/oasdiff/checker/location"
+	"github.com/oasdiff/oasdiff/checker/schemawalk"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -19,7 +21,7 @@ func RequestPropertyMaxItemsUpdatedCheck(diffReport *diff.Diff, operationsSource
 		if maxItemsDiff := info.schemaDiff.MaxItemsDiff; maxItemsDiff != nil &&
 			maxItemsDiff.From != nil &&
 			maxItemsDiff.To != nil {
-			baseSource, revisionSource := SchemaFieldSources(operationsSources, info.operationItem, info.schemaDiff, "maxItems")
+			baseSource, revisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, info.schemaDiff, "maxItems")
 			if isDecreasedValue(maxItemsDiff) {
 				result = append(result, info.newChange(
 					RequestBodyMaxItemsDecreasedId,
@@ -45,8 +47,8 @@ func RequestPropertyMaxItemsUpdatedCheck(diffReport *diff.Diff, operationsSource
 				return
 			}
 
-			propName := propertyFullName(p.propertyPath, p.propertyName)
-			propBaseSource, propRevisionSource := SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "maxItems")
+			propName := schemawalk.PropertyFullName(p.propertyPath, p.propertyName)
+			propBaseSource, propRevisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "maxItems")
 
 			if isDecreasedValue(maxItemsDiff) {
 
diff --git a/checker/check_request_property_max_length_set.go b/checker/check_request_property_max_length_set.go
index 71aa3159..c429e814 100644
--- a/checker/check_request_property_max_length_set.go
+++ b/checker/check_request_property_max_length_set.go
@@ -1,6 +1,8 @@
 package checker
 
 import (
+	"github.com/oasdiff/oasdiff/checker/location"
+	"github.com/oasdiff/oasdiff/checker/schemawalk"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -15,7 +17,7 @@ func RequestPropertyMaxLengthSetCheck(diffReport *diff.Diff, operationsSources *
 	walkModifiedRequestBodySchemas(diffReport, operationsSources, config, func(info mediaTypeInfo) {
 		if maxLengthDiff := info.schemaDiff.MaxLengthDiff; maxLengthDiff != nil &&
 			maxLengthDiff.From == nil && maxLengthDiff.To != nil {
-			_, revisionSource := SchemaFieldSources(operationsSources, info.operationItem, info.schemaDiff, "maxLength")
+			_, revisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, info.schemaDiff, "maxLength")
 			result = append(result, info.newChange(
 				RequestBodyMaxLengthSetId,
 				[]any{maxLengthDiff.To},
@@ -29,10 +31,10 @@ func RequestPropertyMaxLengthSetCheck(diffReport *diff.Diff, operationsSources *
 				return
 			}
 
-			_, propRevisionSource := SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "maxLength")
+			_, propRevisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "maxLength")
 			result = append(result, p.newChange(
 				RequestPropertyMaxLengthSetId,
-				[]any{propertyFullName(p.propertyPath, p.propertyName), maxLengthDiff.To},
+				[]any{schemawalk.PropertyFullName(p.propertyPath, p.propertyName), maxLengthDiff.To},
 				boundSetComment,
 			).WithSources(nil, propRevisionSource))
 		})
diff --git a/checker/check_request_property_max_length_updated.go b/checker/check_request_property_max_length_updated.go
index c154008a..160efbf7 100644
--- a/checker/check_request_property_max_length_updated.go
+++ b/checker/check_request_property_max_length_updated.go
@@ -1,6 +1,8 @@
 package checker
 
 import (
+	"github.com/oasdiff/oasdiff/checker/location"
+	"github.com/oasdiff/oasdiff/checker/schemawalk"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -19,7 +21,7 @@ func RequestPropertyMaxLengthUpdatedCheck(diffReport *diff.Diff, operationsSourc
 		if maxLengthDiff := info.schemaDiff.MaxLengthDiff; maxLengthDiff != nil &&
 			maxLengthDiff.From != nil &&
 			maxLengthDiff.To != nil {
-			baseSource, revisionSource := SchemaFieldSources(operationsSources, info.operationItem, info.schemaDiff, "maxLength")
+			baseSource, revisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, info.schemaDiff, "maxLength")
 			if isDecreasedValue(maxLengthDiff) {
 				result = append(result, info.newChange(
 					RequestBodyMaxLengthDecreasedId,
@@ -45,8 +47,8 @@ func RequestPropertyMaxLengthUpdatedCheck(diffReport *diff.Diff, operationsSourc
 				return
 			}
 
-			propName := propertyFullName(p.propertyPath, p.propertyName)
-			propBaseSource, propRevisionSource := SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "maxLength")
+			propName := schemawalk.PropertyFullName(p.propertyPath, p.propertyName)
+			propBaseSource, propRevisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "maxLength")
 
 			if isDecreasedValue(maxLengthDiff) {
 
diff --git a/checker/check_request_property_max_properties_set.go b/checker/check_request_property_max_properties_set.go
index 789da3db..52bb757f 100644
--- a/checker/check_request_property_max_properties_set.go
+++ b/checker/check_request_property_max_properties_set.go
@@ -1,6 +1,8 @@
 package checker
 
 import (
+	"github.com/oasdiff/oasdiff/checker/location"
+	"github.com/oasdiff/oasdiff/checker/schemawalk"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -15,7 +17,7 @@ func RequestPropertyMaxPropertiesSetCheck(diffReport *diff.Diff, operationsSourc
 	walkModifiedRequestBodySchemas(diffReport, operationsSources, config, func(info mediaTypeInfo) {
 		if maxPropertiesDiff := info.schemaDiff.MaxPropsDiff; maxPropertiesDiff != nil &&
 			maxPropertiesDiff.From == nil && maxPropertiesDiff.To != nil {
-			_, revisionSource := SchemaFieldSources(operationsSources, info.operationItem, info.schemaDiff, "maxProperties")
+			_, revisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, info.schemaDiff, "maxProperties")
 			result = append(result, info.newChange(
 				RequestBodyMaxPropertiesSetId,
 				[]any{maxPropertiesDiff.To},
@@ -29,10 +31,10 @@ func RequestPropertyMaxPropertiesSetCheck(diffReport *diff.Diff, operationsSourc
 				return
 			}
 
-			_, propRevisionSource := SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "maxProperties")
+			_, propRevisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "maxProperties")
 			result = append(result, p.newChange(
 				RequestPropertyMaxPropertiesSetId,
-				[]any{propertyFullName(p.propertyPath, p.propertyName), maxPropertiesDiff.To},
+				[]any{schemawalk.PropertyFullName(p.propertyPath, p.propertyName), maxPropertiesDiff.To},
 				boundSetComment,
 			).WithSources(nil, propRevisionSource))
 		})
diff --git a/checker/check_request_property_max_properties_updated.go b/checker/check_request_property_max_properties_updated.go
index 9e76f12e..c5e16c66 100644
--- a/checker/check_request_property_max_properties_updated.go
+++ b/checker/check_request_property_max_properties_updated.go
@@ -1,6 +1,8 @@
 package checker
 
 import (
+	"github.com/oasdiff/oasdiff/checker/location"
+	"github.com/oasdiff/oasdiff/checker/schemawalk"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -19,7 +21,7 @@ func RequestPropertyMaxPropertiesUpdatedCheck(diffReport *diff.Diff, operationsS
 		if maxPropertiesDiff := info.schemaDiff.MaxPropsDiff; maxPropertiesDiff != nil &&
 			maxPropertiesDiff.From != nil &&
 			maxPropertiesDiff.To != nil {
-			baseSource, revisionSource := SchemaFieldSources(operationsSources, info.operationItem, info.schemaDiff, "maxProperties")
+			baseSource, revisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, info.schemaDiff, "maxProperties")
 			if isDecreasedValue(maxPropertiesDiff) {
 				result = append(result, info.newChange(
 					RequestBodyMaxPropertiesDecreasedId,
@@ -45,8 +47,8 @@ func RequestPropertyMaxPropertiesUpdatedCheck(diffReport *diff.Diff, operationsS
 				return
 			}
 
-			propName := propertyFullName(p.propertyPath, p.propertyName)
-			propBaseSource, propRevisionSource := SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "maxProperties")
+			propName := schemawalk.PropertyFullName(p.propertyPath, p.propertyName)
+			propBaseSource, propRevisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "maxProperties")
 
 			if isDecreasedValue(maxPropertiesDiff) {
 
diff --git a/checker/check_request_property_max_set.go b/checker/check_request_property_max_set.go
index f33f25fd..dcf615ae 100644
--- a/checker/check_request_property_max_set.go
+++ b/checker/check_request_property_max_set.go
@@ -1,6 +1,8 @@
 package checker
 
 import (
+	"github.com/oasdiff/oasdiff/checker/location"
+	"github.com/oasdiff/oasdiff/checker/schemawalk"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -16,7 +18,7 @@ func RequestPropertyMaxSetCheck(diffReport *diff.Diff, operationsSources *diff.O
 
 	walkModifiedRequestBodySchemas(diffReport, operationsSources, config, func(info mediaTypeInfo) {
 		if value, ok := maximumBound.WasSet(info.schemaDiff); ok {
-			_, revisionSource := SchemaFieldSources(operationsSources, info.operationItem, info.schemaDiff, "maximum")
+			_, revisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, info.schemaDiff, "maximum")
 			result = append(result, info.newChange(
 				RequestBodyMaxSetId,
 				[]any{value},
@@ -24,7 +26,7 @@ func RequestPropertyMaxSetCheck(diffReport *diff.Diff, operationsSources *diff.O
 			).WithSources(nil, revisionSource))
 		}
 		if value, ok := exclusiveMaximumBound.WasSet(info.schemaDiff); ok {
-			_, exRevisionSource := SchemaFieldSources(operationsSources, info.operationItem, info.schemaDiff, "exclusiveMaximum")
+			_, exRevisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, info.schemaDiff, "exclusiveMaximum")
 			result = append(result, info.newChange(
 				RequestBodyExclusiveMaxSetId,
 				[]any{value},
@@ -33,10 +35,10 @@ func RequestPropertyMaxSetCheck(diffReport *diff.Diff, operationsSources *diff.O
 		}
 
 		info.walkProperties(func(p propertyInfo) {
-			propName := propertyFullName(p.propertyPath, p.propertyName)
+			propName := schemawalk.PropertyFullName(p.propertyPath, p.propertyName)
 
 			if value, ok := maximumBound.WasSet(p.propertyDiff); ok {
-				_, propRevisionSource := SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "maximum")
+				_, propRevisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "maximum")
 				result = append(result, p.newChange(
 					RequestPropertyMaxSetId,
 					[]any{propName, value},
@@ -45,7 +47,7 @@ func RequestPropertyMaxSetCheck(diffReport *diff.Diff, operationsSources *diff.O
 			}
 
 			if value, ok := exclusiveMaximumBound.WasSet(p.propertyDiff); ok {
-				_, propRevisionSource := SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "exclusiveMaximum")
+				_, propRevisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "exclusiveMaximum")
 				result = append(result, p.newChange(
 					RequestPropertyExclusiveMaxSetId,
 					[]any{propName, value},
diff --git a/checker/check_request_property_max_updated.go b/checker/check_request_property_max_updated.go
index 8ddb98d5..b5c29ceb 100644
--- a/checker/check_request_property_max_updated.go
+++ b/checker/check_request_property_max_updated.go
@@ -1,6 +1,8 @@
 package checker
 
 import (
+	"github.com/oasdiff/oasdiff/checker/location"
+	"github.com/oasdiff/oasdiff/checker/schemawalk"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -23,7 +25,7 @@ func RequestPropertyMaxDecreasedCheck(diffReport *diff.Diff, operationsSources *
 	walkModifiedRequestBodySchemas(diffReport, operationsSources, config, func(info mediaTypeInfo) {
 		if maxDiff := info.schemaDiff.MaxDiff; maxDiff != nil &&
 			maxDiff.From != nil && maxDiff.To != nil {
-			baseSource, revisionSource := SchemaFieldSources(operationsSources, info.operationItem, info.schemaDiff, "maximum")
+			baseSource, revisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, info.schemaDiff, "maximum")
 			if isDecreasedValue(maxDiff) {
 				result = append(result, info.newChange(
 					RequestBodyMaxDecreasedId,
@@ -41,7 +43,7 @@ func RequestPropertyMaxDecreasedCheck(diffReport *diff.Diff, operationsSources *
 		if exMaxDiff := info.schemaDiff.ExclusiveMaxDiff; exMaxDiff != nil &&
 			exMaxDiff.From != nil && exMaxDiff.To != nil &&
 			(isIncreasedValue(exMaxDiff) || isDecreasedValue(exMaxDiff)) {
-			exBaseSource, exRevisionSource := SchemaFieldSources(operationsSources, info.operationItem, info.schemaDiff, "exclusiveMaximum")
+			exBaseSource, exRevisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, info.schemaDiff, "exclusiveMaximum")
 			if isDecreasedValue(exMaxDiff) {
 				result = append(result, info.newChange(
 					RequestBodyExclusiveMaxDecreasedId,
@@ -58,11 +60,11 @@ func RequestPropertyMaxDecreasedCheck(diffReport *diff.Diff, operationsSources *
 		}
 
 		info.walkProperties(func(p propertyInfo) {
-			propName := propertyFullName(p.propertyPath, p.propertyName)
+			propName := schemawalk.PropertyFullName(p.propertyPath, p.propertyName)
 
 			if maxDiff := p.propertyDiff.MaxDiff; maxDiff != nil &&
 				maxDiff.From != nil && maxDiff.To != nil {
-				propBaseSource, propRevisionSource := SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "maximum")
+				propBaseSource, propRevisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "maximum")
 				if isDecreasedValue(maxDiff) {
 					id := RequestPropertyMaxDecreasedId
 					if p.propertyDiff.Revision.ReadOnly {
@@ -85,7 +87,7 @@ func RequestPropertyMaxDecreasedCheck(diffReport *diff.Diff, operationsSources *
 			if exMaxDiff := p.propertyDiff.ExclusiveMaxDiff; exMaxDiff != nil &&
 				exMaxDiff.From != nil && exMaxDiff.To != nil &&
 				(isIncreasedValue(exMaxDiff) || isDecreasedValue(exMaxDiff)) {
-				propBaseSource, propRevisionSource := SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "exclusiveMaximum")
+				propBaseSource, propRevisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "exclusiveMaximum")
 				if isDecreasedValue(exMaxDiff) {
 					id := RequestPropertyExclusiveMaxDecreasedId
 					if p.propertyDiff.Revision.ReadOnly {
diff --git a/checker/check_request_property_min_items_increased.go b/checker/check_request_property_min_items_increased.go
index 5f7e7711..252ae2ea 100644
--- a/checker/check_request_property_min_items_increased.go
+++ b/checker/check_request_property_min_items_increased.go
@@ -1,6 +1,8 @@
 package checker
 
 import (
+	"github.com/oasdiff/oasdiff/checker/location"
+	"github.com/oasdiff/oasdiff/checker/schemawalk"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -15,7 +17,7 @@ func RequestPropertyMinItemsIncreasedCheck(diffReport *diff.Diff, operationsSour
 	walkModifiedRequestBodySchemas(diffReport, operationsSources, config, func(info mediaTypeInfo) {
 		if minItemsDiff := info.schemaDiff.MinItemsDiff; minItemsDiff != nil &&
 			!uintBoundSet(minItemsDiff) && isIncreasedValue(minItemsDiff) {
-			baseSource, revisionSource := SchemaFieldSources(operationsSources, info.operationItem, info.schemaDiff, "minItems")
+			baseSource, revisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, info.schemaDiff, "minItems")
 			result = append(result, info.newChange(
 				RequestBodyMinItemsIncreasedId,
 				[]any{minItemsDiff.To},
@@ -32,10 +34,10 @@ func RequestPropertyMinItemsIncreasedCheck(diffReport *diff.Diff, operationsSour
 				return
 			}
 
-			propBaseSource, propRevisionSource := SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "minItems")
+			propBaseSource, propRevisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "minItems")
 			result = append(result, p.newChange(
 				RequestPropertyMinItemsIncreasedId,
-				[]any{propertyFullName(p.propertyPath, p.propertyName), minItemsDiff.To},
+				[]any{schemawalk.PropertyFullName(p.propertyPath, p.propertyName), minItemsDiff.To},
 				"",
 			).WithSources(propBaseSource, propRevisionSource))
 		})
diff --git a/checker/check_request_property_min_items_set.go b/checker/check_request_property_min_items_set.go
index 35996f67..6a547263 100644
--- a/checker/check_request_property_min_items_set.go
+++ b/checker/check_request_property_min_items_set.go
@@ -1,6 +1,8 @@
 package checker
 
 import (
+	"github.com/oasdiff/oasdiff/checker/location"
+	"github.com/oasdiff/oasdiff/checker/schemawalk"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -14,7 +16,7 @@ func RequestPropertyMinItemsSetCheck(diffReport *diff.Diff, operationsSources *d
 
 	walkModifiedRequestBodySchemas(diffReport, operationsSources, config, func(info mediaTypeInfo) {
 		if minItemsDiff := info.schemaDiff.MinItemsDiff; uintBoundSet(minItemsDiff) {
-			_, revisionSource := SchemaFieldSources(operationsSources, info.operationItem, info.schemaDiff, "minItems")
+			_, revisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, info.schemaDiff, "minItems")
 			result = append(result, info.newChange(
 				RequestBodyMinItemsSetId,
 				[]any{minItemsDiff.To},
@@ -28,10 +30,10 @@ func RequestPropertyMinItemsSetCheck(diffReport *diff.Diff, operationsSources *d
 				return
 			}
 
-			_, propRevisionSource := SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "minItems")
+			_, propRevisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "minItems")
 			result = append(result, p.newChange(
 				RequestPropertyMinItemsSetId,
-				[]any{propertyFullName(p.propertyPath, p.propertyName), minItemsDiff.To},
+				[]any{schemawalk.PropertyFullName(p.propertyPath, p.propertyName), minItemsDiff.To},
 				boundSetComment,
 			).WithSources(nil, propRevisionSource))
 		})
diff --git a/checker/check_request_property_min_length_updated.go b/checker/check_request_property_min_length_updated.go
index 8c288faf..a0f7546b 100644
--- a/checker/check_request_property_min_length_updated.go
+++ b/checker/check_request_property_min_length_updated.go
@@ -1,6 +1,8 @@
 package checker
 
 import (
+	"github.com/oasdiff/oasdiff/checker/location"
+	"github.com/oasdiff/oasdiff/checker/schemawalk"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -17,7 +19,7 @@ func RequestPropertyMinLengthUpdatedCheck(diffReport *diff.Diff, operationsSourc
 	walkModifiedRequestBodySchemas(diffReport, operationsSources, config, func(info mediaTypeInfo) {
 		if minLengthDiff := info.schemaDiff.MinLengthDiff; minLengthDiff != nil &&
 			!uintBoundSet(minLengthDiff) && !uintBoundUnset(minLengthDiff) {
-			baseSource, revisionSource := SchemaFieldSources(operationsSources, info.operationItem, info.schemaDiff, "minLength")
+			baseSource, revisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, info.schemaDiff, "minLength")
 			id := RequestBodyMinLengthDecreasedId
 			if isIncreasedValue(minLengthDiff) {
 				id = RequestBodyMinLengthIncreasedId
@@ -35,8 +37,8 @@ func RequestPropertyMinLengthUpdatedCheck(diffReport *diff.Diff, operationsSourc
 				return
 			}
 
-			propName := propertyFullName(p.propertyPath, p.propertyName)
-			propBaseSource, propRevisionSource := SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "minLength")
+			propName := schemawalk.PropertyFullName(p.propertyPath, p.propertyName)
+			propBaseSource, propRevisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "minLength")
 			id := RequestPropertyMinLengthIncreasedId
 			if isDecreasedValue(minLengthDiff) {
 				id = RequestPropertyMinLengthDecreasedId
diff --git a/checker/check_request_property_min_properties_increased.go b/checker/check_request_property_min_properties_increased.go
index 6245b094..eac2c949 100644
--- a/checker/check_request_property_min_properties_increased.go
+++ b/checker/check_request_property_min_properties_increased.go
@@ -1,6 +1,8 @@
 package checker
 
 import (
+	"github.com/oasdiff/oasdiff/checker/location"
+	"github.com/oasdiff/oasdiff/checker/schemawalk"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -15,7 +17,7 @@ func RequestPropertyMinPropertiesIncreasedCheck(diffReport *diff.Diff, operation
 	walkModifiedRequestBodySchemas(diffReport, operationsSources, config, func(info mediaTypeInfo) {
 		if minPropertiesDiff := info.schemaDiff.MinPropsDiff; minPropertiesDiff != nil &&
 			!uintBoundSet(minPropertiesDiff) && isIncreasedValue(minPropertiesDiff) {
-			baseSource, revisionSource := SchemaFieldSources(operationsSources, info.operationItem, info.schemaDiff, "minProperties")
+			baseSource, revisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, info.schemaDiff, "minProperties")
 			result = append(result, info.newChange(
 				RequestBodyMinPropertiesIncreasedId,
 				[]any{minPropertiesDiff.To},
@@ -32,10 +34,10 @@ func RequestPropertyMinPropertiesIncreasedCheck(diffReport *diff.Diff, operation
 				return
 			}
 
-			propBaseSource, propRevisionSource := SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "minProperties")
+			propBaseSource, propRevisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "minProperties")
 			result = append(result, p.newChange(
 				RequestPropertyMinPropertiesIncreasedId,
-				[]any{propertyFullName(p.propertyPath, p.propertyName), minPropertiesDiff.To},
+				[]any{schemawalk.PropertyFullName(p.propertyPath, p.propertyName), minPropertiesDiff.To},
 				"",
 			).WithSources(propBaseSource, propRevisionSource))
 		})
diff --git a/checker/check_request_property_min_set.go b/checker/check_request_property_min_set.go
index cc6b017a..632f922e 100644
--- a/checker/check_request_property_min_set.go
+++ b/checker/check_request_property_min_set.go
@@ -1,6 +1,8 @@
 package checker
 
 import (
+	"github.com/oasdiff/oasdiff/checker/location"
+	"github.com/oasdiff/oasdiff/checker/schemawalk"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -16,7 +18,7 @@ func RequestPropertyMinSetCheck(diffReport *diff.Diff, operationsSources *diff.O
 
 	walkModifiedRequestBodySchemas(diffReport, operationsSources, config, func(info mediaTypeInfo) {
 		if value, ok := minimumBound.WasSet(info.schemaDiff); ok {
-			_, revisionSource := SchemaFieldSources(operationsSources, info.operationItem, info.schemaDiff, "minimum")
+			_, revisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, info.schemaDiff, "minimum")
 			result = append(result, info.newChange(
 				RequestBodyMinSetId,
 				[]any{value},
@@ -24,7 +26,7 @@ func RequestPropertyMinSetCheck(diffReport *diff.Diff, operationsSources *diff.O
 			).WithSources(nil, revisionSource))
 		}
 		if value, ok := exclusiveMinimumBound.WasSet(info.schemaDiff); ok {
-			_, exRevisionSource := SchemaFieldSources(operationsSources, info.operationItem, info.schemaDiff, "exclusiveMinimum")
+			_, exRevisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, info.schemaDiff, "exclusiveMinimum")
 			result = append(result, info.newChange(
 				RequestBodyExclusiveMinSetId,
 				[]any{value},
@@ -33,10 +35,10 @@ func RequestPropertyMinSetCheck(diffReport *diff.Diff, operationsSources *diff.O
 		}
 
 		info.walkProperties(func(p propertyInfo) {
-			propName := propertyFullName(p.propertyPath, p.propertyName)
+			propName := schemawalk.PropertyFullName(p.propertyPath, p.propertyName)
 
 			if value, ok := minimumBound.WasSet(p.propertyDiff); ok {
-				_, propRevisionSource := SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "minimum")
+				_, propRevisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "minimum")
 				result = append(result, p.newChange(
 					RequestPropertyMinSetId,
 					[]any{propName, value},
@@ -45,7 +47,7 @@ func RequestPropertyMinSetCheck(diffReport *diff.Diff, operationsSources *diff.O
 			}
 
 			if value, ok := exclusiveMinimumBound.WasSet(p.propertyDiff); ok {
-				_, propRevisionSource := SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "exclusiveMinimum")
+				_, propRevisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "exclusiveMinimum")
 				result = append(result, p.newChange(
 					RequestPropertyExclusiveMinSetId,
 					[]any{propName, value},
diff --git a/checker/check_request_property_min_updated.go b/checker/check_request_property_min_updated.go
index b4fb708c..a9188bae 100644
--- a/checker/check_request_property_min_updated.go
+++ b/checker/check_request_property_min_updated.go
@@ -1,6 +1,8 @@
 package checker
 
 import (
+	"github.com/oasdiff/oasdiff/checker/location"
+	"github.com/oasdiff/oasdiff/checker/schemawalk"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -23,7 +25,7 @@ func RequestPropertyMinIncreasedCheck(diffReport *diff.Diff, operationsSources *
 	walkModifiedRequestBodySchemas(diffReport, operationsSources, config, func(info mediaTypeInfo) {
 		if minDiff := info.schemaDiff.MinDiff; minDiff != nil &&
 			minDiff.From != nil && minDiff.To != nil {
-			baseSource, revisionSource := SchemaFieldSources(operationsSources, info.operationItem, info.schemaDiff, "minimum")
+			baseSource, revisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, info.schemaDiff, "minimum")
 			if isIncreasedValue(minDiff) {
 				result = append(result, info.newChange(
 					RequestBodyMinIncreasedId,
@@ -41,7 +43,7 @@ func RequestPropertyMinIncreasedCheck(diffReport *diff.Diff, operationsSources *
 		if exMinDiff := info.schemaDiff.ExclusiveMinDiff; exMinDiff != nil &&
 			exMinDiff.From != nil && exMinDiff.To != nil &&
 			(isIncreasedValue(exMinDiff) || isDecreasedValue(exMinDiff)) {
-			exBaseSource, exRevisionSource := SchemaFieldSources(operationsSources, info.operationItem, info.schemaDiff, "exclusiveMinimum")
+			exBaseSource, exRevisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, info.schemaDiff, "exclusiveMinimum")
 			if isIncreasedValue(exMinDiff) {
 				result = append(result, info.newChange(
 					RequestBodyExclusiveMinIncreasedId,
@@ -58,11 +60,11 @@ func RequestPropertyMinIncreasedCheck(diffReport *diff.Diff, operationsSources *
 		}
 
 		info.walkProperties(func(p propertyInfo) {
-			propName := propertyFullName(p.propertyPath, p.propertyName)
+			propName := schemawalk.PropertyFullName(p.propertyPath, p.propertyName)
 
 			if minDiff := p.propertyDiff.MinDiff; minDiff != nil &&
 				minDiff.From != nil && minDiff.To != nil {
-				propBaseSource, propRevisionSource := SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "minimum")
+				propBaseSource, propRevisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "minimum")
 				if isIncreasedValue(minDiff) {
 					id := RequestPropertyMinIncreasedId
 					if p.propertyDiff.Revision.ReadOnly {
@@ -85,7 +87,7 @@ func RequestPropertyMinIncreasedCheck(diffReport *diff.Diff, operationsSources *
 			if exMinDiff := p.propertyDiff.ExclusiveMinDiff; exMinDiff != nil &&
 				exMinDiff.From != nil && exMinDiff.To != nil &&
 				(isIncreasedValue(exMinDiff) || isDecreasedValue(exMinDiff)) {
-				propBaseSource, propRevisionSource := SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "exclusiveMinimum")
+				propBaseSource, propRevisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "exclusiveMinimum")
 				if isIncreasedValue(exMinDiff) {
 					id := RequestPropertyExclusiveMinIncreasedId
 					if p.propertyDiff.Revision.ReadOnly {
diff --git a/checker/check_request_property_multiple_of_updated.go b/checker/check_request_property_multiple_of_updated.go
index a6f35154..166cfd52 100644
--- a/checker/check_request_property_multiple_of_updated.go
+++ b/checker/check_request_property_multiple_of_updated.go
@@ -4,6 +4,8 @@ import (
 	"math/big"
 	"strconv"
 
+	"github.com/oasdiff/oasdiff/checker/location"
+	"github.com/oasdiff/oasdiff/checker/schemawalk"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -40,7 +42,7 @@ func RequestPropertyMultipleOfUpdatedCheck(diffReport *diff.Diff, operationsSour
 
 	walkModifiedRequestBodySchemas(diffReport, operationsSources, config, func(info mediaTypeInfo) {
 		if multipleOfDiff := info.schemaDiff.MultipleOfDiff; multipleOfDiff != nil {
-			baseSource, revisionSource := SchemaFieldSources(operationsSources, info.operationItem, info.schemaDiff, "multipleOf")
+			baseSource, revisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, info.schemaDiff, "multipleOf")
 			switch {
 			case multipleOfDiff.From == nil:
 				result = append(result, info.newChange(
@@ -75,8 +77,8 @@ func RequestPropertyMultipleOfUpdatedCheck(diffReport *diff.Diff, operationsSour
 				return
 			}
 
-			propName := propertyFullName(p.propertyPath, p.propertyName)
-			propBaseSource, propRevisionSource := SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "multipleOf")
+			propName := schemawalk.PropertyFullName(p.propertyPath, p.propertyName)
+			propBaseSource, propRevisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "multipleOf")
 			switch {
 			case multipleOfDiff.From == nil:
 				result = append(result, p.newChange(
diff --git a/checker/check_request_property_one_of_updated.go b/checker/check_request_property_one_of_updated.go
index 33dcd97a..d1af4580 100644
--- a/checker/check_request_property_one_of_updated.go
+++ b/checker/check_request_property_one_of_updated.go
@@ -1,6 +1,8 @@
 package checker
 
 import (
+	"github.com/oasdiff/oasdiff/checker/location"
+	"github.com/oasdiff/oasdiff/checker/schemawalk"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -18,12 +20,12 @@ func RequestPropertyOneOfUpdatedCheck(diffReport *diff.Diff, operationsSources *
 
 		if info.schemaDiff.OneOfDiff != nil {
 			if added := info.schemaDiff.OneOfDiff.Added; len(added) > 0 {
-				baseSource, revisionSource := SubschemaSources(operationsSources, info.operationItem, info.schemaDiff, "oneOf", -1, added[0].Index)
+				baseSource, revisionSource := location.SubschemaSources(operationsSources, info.operationItem, info.schemaDiff, "oneOf", -1, added[0].Index)
 				result = append(result, info.newChange(RequestBodyOneOfAddedId, []any{added.String()}, "").
 					WithSources(baseSource, revisionSource))
 			}
 			if deleted := info.schemaDiff.OneOfDiff.Deleted; len(deleted) > 0 {
-				baseSource, revisionSource := SubschemaSources(operationsSources, info.operationItem, info.schemaDiff, "oneOf", deleted[0].Index, -1)
+				baseSource, revisionSource := location.SubschemaSources(operationsSources, info.operationItem, info.schemaDiff, "oneOf", deleted[0].Index, -1)
 				result = append(result, info.newChange(RequestBodyOneOfRemovedId, []any{deleted.String()}, "").
 					WithSources(baseSource, revisionSource))
 			}
@@ -33,15 +35,15 @@ func RequestPropertyOneOfUpdatedCheck(diffReport *diff.Diff, operationsSources *
 			if p.propertyDiff.OneOfDiff == nil {
 				return
 			}
-			propName := propertyFullName(p.propertyPath, p.propertyName)
+			propName := schemawalk.PropertyFullName(p.propertyPath, p.propertyName)
 
 			if added := p.propertyDiff.OneOfDiff.Added; len(added) > 0 {
-				propBaseSource, propRevisionSource := SubschemaSources(operationsSources, info.operationItem, p.propertyDiff, "oneOf", -1, added[0].Index)
+				propBaseSource, propRevisionSource := location.SubschemaSources(operationsSources, info.operationItem, p.propertyDiff, "oneOf", -1, added[0].Index)
 				result = append(result, p.newChange(RequestPropertyOneOfAddedId, []any{added.String(), propName}, "").
 					WithSources(propBaseSource, propRevisionSource))
 			}
 			if deleted := p.propertyDiff.OneOfDiff.Deleted; len(deleted) > 0 {
-				propBaseSource, propRevisionSource := SubschemaSources(operationsSources, info.operationItem, p.propertyDiff, "oneOf", deleted[0].Index, -1)
+				propBaseSource, propRevisionSource := location.SubschemaSources(operationsSources, info.operationItem, p.propertyDiff, "oneOf", deleted[0].Index, -1)
 				result = append(result, p.newChange(RequestPropertyOneOfRemovedId, []any{deleted.String(), propName}, "").
 					WithSources(propBaseSource, propRevisionSource))
 			}
diff --git a/checker/check_request_property_pattern_added_or_changed.go b/checker/check_request_property_pattern_added_or_changed.go
index e2c17ce1..585ba851 100644
--- a/checker/check_request_property_pattern_added_or_changed.go
+++ b/checker/check_request_property_pattern_added_or_changed.go
@@ -1,6 +1,8 @@
 package checker
 
 import (
+	"github.com/oasdiff/oasdiff/checker/location"
+	"github.com/oasdiff/oasdiff/checker/schemawalk"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -21,8 +23,8 @@ func RequestPropertyPatternUpdatedCheck(diffReport *diff.Diff, operationsSources
 				return
 			}
 
-			propName := propertyFullName(p.propertyPath, p.propertyName)
-			propBaseSource, propRevisionSource := SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "pattern")
+			propName := schemawalk.PropertyFullName(p.propertyPath, p.propertyName)
+			propBaseSource, propRevisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "pattern")
 
 			if patternDiff.To == "" {
 				result = append(result, p.newChange(
diff --git a/checker/check_request_property_pattern_properties_updated.go b/checker/check_request_property_pattern_properties_updated.go
index 56607688..9ada5bc6 100644
--- a/checker/check_request_property_pattern_properties_updated.go
+++ b/checker/check_request_property_pattern_properties_updated.go
@@ -1,6 +1,8 @@
 package checker
 
 import (
+	"github.com/oasdiff/oasdiff/checker/location"
+	"github.com/oasdiff/oasdiff/checker/schemawalk"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -18,12 +20,12 @@ func RequestPropertyPatternPropertiesUpdatedCheck(diffReport *diff.Diff, operati
 		if info.schemaDiff.PatternPropertiesDiff != nil {
 			patPropsDiff := info.schemaDiff.PatternPropertiesDiff
 			for _, pattern := range patPropsDiff.Added {
-				revisionSource := schemaMapItemSource(operationsSources, info.operationItem.Revision, patPropsDiff.Revision, pattern)
+				revisionSource := location.SchemaMapItemSource(operationsSources, info.operationItem.Revision, patPropsDiff.Revision, pattern)
 				result = append(result, info.newChange(RequestBodyPatternPropertyAddedId, []any{pattern}, "").
 					WithSources(nil, revisionSource))
 			}
 			for _, pattern := range patPropsDiff.Deleted {
-				baseSource := schemaMapItemSource(operationsSources, info.operationItem.Base, patPropsDiff.Base, pattern)
+				baseSource := location.SchemaMapItemSource(operationsSources, info.operationItem.Base, patPropsDiff.Base, pattern)
 				result = append(result, info.newChange(RequestBodyPatternPropertyRemovedId, []any{pattern}, "").
 					WithSources(baseSource, nil))
 			}
@@ -33,15 +35,15 @@ func RequestPropertyPatternPropertiesUpdatedCheck(diffReport *diff.Diff, operati
 			if p.propertyDiff.PatternPropertiesDiff == nil {
 				return
 			}
-			propName := propertyFullName(p.propertyPath, p.propertyName)
+			propName := schemawalk.PropertyFullName(p.propertyPath, p.propertyName)
 			patPropsDiff := p.propertyDiff.PatternPropertiesDiff
 			for _, pattern := range patPropsDiff.Added {
-				revisionSource := schemaMapItemSource(operationsSources, info.operationItem.Revision, patPropsDiff.Revision, pattern)
+				revisionSource := location.SchemaMapItemSource(operationsSources, info.operationItem.Revision, patPropsDiff.Revision, pattern)
 				result = append(result, p.newChange(RequestPropertyPatternPropertyAddedId, []any{pattern, propName}, "").
 					WithSources(nil, revisionSource))
 			}
 			for _, pattern := range patPropsDiff.Deleted {
-				baseSource := schemaMapItemSource(operationsSources, info.operationItem.Base, patPropsDiff.Base, pattern)
+				baseSource := location.SchemaMapItemSource(operationsSources, info.operationItem.Base, patPropsDiff.Base, pattern)
 				result = append(result, p.newChange(RequestPropertyPatternPropertyRemovedId, []any{pattern, propName}, "").
 					WithSources(baseSource, nil))
 			}
diff --git a/checker/check_request_property_prefix_items_updated.go b/checker/check_request_property_prefix_items_updated.go
index db28fded..0f8d7114 100644
--- a/checker/check_request_property_prefix_items_updated.go
+++ b/checker/check_request_property_prefix_items_updated.go
@@ -1,6 +1,8 @@
 package checker
 
 import (
+	"github.com/oasdiff/oasdiff/checker/location"
+	"github.com/oasdiff/oasdiff/checker/schemawalk"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -22,7 +24,7 @@ func RequestPropertyPrefixItemsUpdatedCheck(diffReport *diff.Diff, operationsSou
 
 	walkModifiedRequestBodySchemas(diffReport, operationsSources, config, func(info mediaTypeInfo) {
 		if prefixItemsChangedContract(info.schemaDiff) {
-			baseSource, revisionSource := SchemaFieldSources(operationsSources, info.operationItem, info.schemaDiff, "prefixItems")
+			baseSource, revisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, info.schemaDiff, "prefixItems")
 			if len(info.schemaDiff.PrefixItemsDiff.Added) > 0 {
 				result = append(result, info.newChange(RequestBodyPrefixItemsAddedId, []any{info.schemaDiff.PrefixItemsDiff.Added.String()}, PrefixItemsChangedCommentId).
 					WithSources(nil, revisionSource))
@@ -37,8 +39,8 @@ func RequestPropertyPrefixItemsUpdatedCheck(diffReport *diff.Diff, operationsSou
 			if !prefixItemsChangedContract(p.propertyDiff) {
 				return
 			}
-			propName := propertyFullName(p.propertyPath, p.propertyName)
-			propBaseSource, propRevisionSource := SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "prefixItems")
+			propName := schemawalk.PropertyFullName(p.propertyPath, p.propertyName)
+			propBaseSource, propRevisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "prefixItems")
 
 			if len(p.propertyDiff.PrefixItemsDiff.Added) > 0 {
 				result = append(result, p.newChange(RequestPropertyPrefixItemsAddedId, []any{p.propertyDiff.PrefixItemsDiff.Added.String(), propName}, PrefixItemsChangedCommentId).
diff --git a/checker/check_request_property_property_names_updated.go b/checker/check_request_property_property_names_updated.go
index 90fabda5..ba2d995e 100644
--- a/checker/check_request_property_property_names_updated.go
+++ b/checker/check_request_property_property_names_updated.go
@@ -1,6 +1,8 @@
 package checker
 
 import (
+	"github.com/oasdiff/oasdiff/checker/location"
+	"github.com/oasdiff/oasdiff/checker/schemawalk"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -16,7 +18,7 @@ func RequestPropertyPropertyNamesUpdatedCheck(diffReport *diff.Diff, operationsS
 
 	walkModifiedRequestBodySchemas(diffReport, operationsSources, config, func(info mediaTypeInfo) {
 		if info.schemaDiff.PropertyNamesDiff != nil {
-			baseSource, revisionSource := SchemaFieldSources(operationsSources, info.operationItem, info.schemaDiff, "propertyNames")
+			baseSource, revisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, info.schemaDiff, "propertyNames")
 			if info.schemaDiff.PropertyNamesDiff.SchemaAdded {
 				result = append(result, info.newChange(RequestBodyPropertyNamesAddedId, nil, "").
 					WithSources(nil, revisionSource))
@@ -31,8 +33,8 @@ func RequestPropertyPropertyNamesUpdatedCheck(diffReport *diff.Diff, operationsS
 			if p.propertyDiff.PropertyNamesDiff == nil {
 				return
 			}
-			propName := propertyFullName(p.propertyPath, p.propertyName)
-			propBaseSource, propRevisionSource := SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "propertyNames")
+			propName := schemawalk.PropertyFullName(p.propertyPath, p.propertyName)
+			propBaseSource, propRevisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "propertyNames")
 			if p.propertyDiff.PropertyNamesDiff.SchemaAdded {
 				result = append(result, p.newChange(RequestPropertyPropertyNamesAddedId, []any{propName}, "").
 					WithSources(nil, propRevisionSource))
diff --git a/checker/check_request_property_required_updated.go b/checker/check_request_property_required_updated.go
index 68347c58..de37660e 100644
--- a/checker/check_request_property_required_updated.go
+++ b/checker/check_request_property_required_updated.go
@@ -1,6 +1,8 @@
 package checker
 
 import (
+	"github.com/oasdiff/oasdiff/checker/location"
+	"github.com/oasdiff/oasdiff/checker/schemawalk"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -18,14 +20,17 @@ func RequestPropertyRequiredUpdatedCheck(diffReport *diff.Diff, operationsSource
 			if schemaDiff.RequiredDiff == nil {
 				return
 			}
+			newChange := func(id string, args []any, comment string) ApiChange {
+				return info.newChange(id, args, comment).WithSchema(info.schemaDiff, schemaDiff, schemawalk.PropertyFullName(propertyPath, propertyName))
+			}
 			for _, changedRequiredPropertyName := range schemaDiff.RequiredDiff.Added {
 				if !changedRequiredPropertyRelevant(schemaDiff, changedRequiredPropertyName) {
 					continue
 				}
-				srcBase, srcRevision := SchemaAddedItemSources(operationsSources, info.operationItem, schemaDiff, "required", changedRequiredPropertyName)
-				args := []any{propertyFullName(propertyPath, propertyFullName(propertyName, changedRequiredPropertyName))}
+				srcBase, srcRevision := location.SchemaAddedItemSources(operationsSources, info.operationItem, schemaDiff, "required", changedRequiredPropertyName)
+				args := []any{schemawalk.PropertyFullName(propertyPath, schemawalk.PropertyFullName(propertyName, changedRequiredPropertyName))}
 				if schemaDiff.Revision.Properties[changedRequiredPropertyName].Value.Default == nil {
-					result = append(result, info.newChange(RequestPropertyBecameRequiredId, args, "").
+					result = append(result, newChange(RequestPropertyBecameRequiredId, args, "").
 						WithSources(srcBase, srcRevision))
 				} else {
 					// The property has a default value, but a request that omits a
@@ -33,7 +38,7 @@ func RequestPropertyRequiredUpdatedCheck(diffReport *diff.Diff, operationsSource
 					// default is a server-side fallback, not a validity rule). So this
 					// is breaking, same as the no-default case, with a comment
 					// explaining why the default does not make it safe.
-					result = append(result, info.newChange(RequestPropertyBecameRequiredWithDefaultId, args, RequiredRequestPropertyWithDefaultCommentId).
+					result = append(result, newChange(RequestPropertyBecameRequiredWithDefaultId, args, RequiredRequestPropertyWithDefaultCommentId).
 						WithSources(srcBase, srcRevision))
 				}
 			}
@@ -41,9 +46,9 @@ func RequestPropertyRequiredUpdatedCheck(diffReport *diff.Diff, operationsSource
 				if !changedRequiredPropertyRelevant(schemaDiff, changedRequiredPropertyName) {
 					continue
 				}
-				srcBase, srcRevision := SchemaDeletedItemSources(operationsSources, info.operationItem, schemaDiff, "required", changedRequiredPropertyName)
-				args := []any{propertyFullName(propertyPath, propertyFullName(propertyName, changedRequiredPropertyName))}
-				result = append(result, info.newChange(RequestPropertyBecameOptionalId, args, "").
+				srcBase, srcRevision := location.SchemaDeletedItemSources(operationsSources, info.operationItem, schemaDiff, "required", changedRequiredPropertyName)
+				args := []any{schemawalk.PropertyFullName(propertyPath, schemawalk.PropertyFullName(propertyName, changedRequiredPropertyName))}
+				result = append(result, newChange(RequestPropertyBecameOptionalId, args, "").
 					WithSources(srcBase, srcRevision))
 			}
 		}
diff --git a/checker/check_request_property_type_changed.go b/checker/check_request_property_type_changed.go
index cd328001..46b5c187 100644
--- a/checker/check_request_property_type_changed.go
+++ b/checker/check_request_property_type_changed.go
@@ -1,6 +1,8 @@
 package checker
 
 import (
+	"github.com/oasdiff/oasdiff/checker/location"
+	"github.com/oasdiff/oasdiff/checker/schemawalk"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -43,7 +45,7 @@ func RequestPropertyTypeChangedCheck(diffReport *diff.Diff, operationsSources *d
 		if !typeDiff.Empty() || !formatDiff.Empty() {
 			id, comment := requestTypeChangeId(typeDiff, formatDiff, isStronglyTyped(info.mediaType), TypeChangeLooselyTypedCommentId, schemaDiff,
 				RequestBodyTypeGeneralizedId, RequestBodyTypeCompatibleId, RequestBodyTypeChangedId)
-			baseSource, revisionSource := SchemaFieldSources(operationsSources, info.operationItem, schemaDiff, "type")
+			baseSource, revisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, schemaDiff, "type")
 			result = append(result, info.newChange(
 				id,
 				[]any{getTypeFormatDimension(schemaDiff), getBaseTypeFormat(schemaDiff), getRevisionTypeFormat(schemaDiff)},
@@ -63,10 +65,10 @@ func RequestPropertyTypeChangedCheck(diffReport *diff.Diff, operationsSources *d
 			if !propTypeDiff.Empty() || !propFormatDiff.Empty() {
 				id, comment := requestTypeChangeId(propTypeDiff, propFormatDiff, isStronglyTyped(info.mediaType), TypeChangeLooselyTypedCommentId, propSchemaDiff,
 					RequestPropertyTypeGeneralizedId, RequestPropertyTypeCompatibleId, RequestPropertyTypeChangedId)
-				propBaseSource, propRevisionSource := SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "type")
+				propBaseSource, propRevisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "type")
 				result = append(result, p.newChange(
 					id,
-					[]any{propertyFullName(p.propertyPath, p.propertyName), getTypeFormatDimension(propSchemaDiff), getBaseTypeFormat(propSchemaDiff), getRevisionTypeFormat(propSchemaDiff)},
+					[]any{schemawalk.PropertyFullName(p.propertyPath, p.propertyName), getTypeFormatDimension(propSchemaDiff), getBaseTypeFormat(propSchemaDiff), getRevisionTypeFormat(propSchemaDiff)},
 					comment,
 				).WithSources(propBaseSource, propRevisionSource))
 			}
diff --git a/checker/check_request_property_unevaluated_updated.go b/checker/check_request_property_unevaluated_updated.go
index 65977586..46ffab6d 100644
--- a/checker/check_request_property_unevaluated_updated.go
+++ b/checker/check_request_property_unevaluated_updated.go
@@ -1,6 +1,8 @@
 package checker
 
 import (
+	"github.com/oasdiff/oasdiff/checker/location"
+	"github.com/oasdiff/oasdiff/checker/schemawalk"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -21,7 +23,7 @@ func RequestPropertyUnevaluatedUpdatedCheck(diffReport *diff.Diff, operationsSou
 
 	walkModifiedRequestBodySchemas(diffReport, operationsSources, config, func(info mediaTypeInfo) {
 		if info.schemaDiff.UnevaluatedItemsDiff != nil {
-			baseSource, revisionSource := SchemaFieldSources(operationsSources, info.operationItem, info.schemaDiff, "unevaluatedItems")
+			baseSource, revisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, info.schemaDiff, "unevaluatedItems")
 			if info.schemaDiff.UnevaluatedItemsDiff.SchemaAdded {
 				result = append(result, info.newChange(RequestBodyUnevaluatedItemsAddedId, nil, "").
 					WithSources(nil, revisionSource))
@@ -33,7 +35,7 @@ func RequestPropertyUnevaluatedUpdatedCheck(diffReport *diff.Diff, operationsSou
 		}
 
 		if info.schemaDiff.UnevaluatedPropertiesDiff != nil {
-			baseSource, revisionSource := SchemaFieldSources(operationsSources, info.operationItem, info.schemaDiff, "unevaluatedProperties")
+			baseSource, revisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, info.schemaDiff, "unevaluatedProperties")
 			if info.schemaDiff.UnevaluatedPropertiesDiff.SchemaAdded {
 				result = append(result, info.newChange(RequestBodyUnevaluatedPropertiesAddedId, nil, "").
 					WithSources(nil, revisionSource))
@@ -45,10 +47,10 @@ func RequestPropertyUnevaluatedUpdatedCheck(diffReport *diff.Diff, operationsSou
 		}
 
 		info.walkProperties(func(p propertyInfo) {
-			propName := propertyFullName(p.propertyPath, p.propertyName)
+			propName := schemawalk.PropertyFullName(p.propertyPath, p.propertyName)
 
 			if p.propertyDiff.UnevaluatedItemsDiff != nil {
-				propBaseSource, propRevisionSource := SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "unevaluatedItems")
+				propBaseSource, propRevisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "unevaluatedItems")
 				if p.propertyDiff.UnevaluatedItemsDiff.SchemaAdded {
 					result = append(result, p.newChange(RequestPropertyUnevaluatedItemsAddedId, []any{propName}, "").
 						WithSources(nil, propRevisionSource))
@@ -60,7 +62,7 @@ func RequestPropertyUnevaluatedUpdatedCheck(diffReport *diff.Diff, operationsSou
 			}
 
 			if p.propertyDiff.UnevaluatedPropertiesDiff != nil {
-				propBaseSource, propRevisionSource := SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "unevaluatedProperties")
+				propBaseSource, propRevisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "unevaluatedProperties")
 				if p.propertyDiff.UnevaluatedPropertiesDiff.SchemaAdded {
 					result = append(result, p.newChange(RequestPropertyUnevaluatedPropertiesAddedId, []any{propName}, "").
 						WithSources(nil, propRevisionSource))
diff --git a/checker/check_request_property_unique_items_updated.go b/checker/check_request_property_unique_items_updated.go
index b112801e..56b4d6cb 100644
--- a/checker/check_request_property_unique_items_updated.go
+++ b/checker/check_request_property_unique_items_updated.go
@@ -1,6 +1,8 @@
 package checker
 
 import (
+	"github.com/oasdiff/oasdiff/checker/location"
+	"github.com/oasdiff/oasdiff/checker/schemawalk"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -16,7 +18,7 @@ func RequestPropertyUniqueItemsUpdatedCheck(diffReport *diff.Diff, operationsSou
 
 	walkModifiedRequestBodySchemas(diffReport, operationsSources, config, func(info mediaTypeInfo) {
 		if uniqueItemsDiff := info.schemaDiff.UniqueItemsDiff; uniqueItemsDiff != nil {
-			baseSource, revisionSource := SchemaFieldSources(operationsSources, info.operationItem, info.schemaDiff, "uniqueItems")
+			baseSource, revisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, info.schemaDiff, "uniqueItems")
 			if uniqueItemsDiff.To == true {
 				result = append(result, info.newChange(
 					RequestBodyUniqueItemsSetId,
@@ -38,8 +40,8 @@ func RequestPropertyUniqueItemsUpdatedCheck(diffReport *diff.Diff, operationsSou
 				return
 			}
 
-			propName := propertyFullName(p.propertyPath, p.propertyName)
-			propBaseSource, propRevisionSource := SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "uniqueItems")
+			propName := schemawalk.PropertyFullName(p.propertyPath, p.propertyName)
+			propBaseSource, propRevisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "uniqueItems")
 
 			if uniqueItemsDiff.To == true {
 				result = append(result, p.newChange(
diff --git a/checker/check_request_property_updated.go b/checker/check_request_property_updated.go
index d108b855..6413a4bb 100644
--- a/checker/check_request_property_updated.go
+++ b/checker/check_request_property_updated.go
@@ -4,6 +4,8 @@ import (
 	"slices"
 
 	"github.com/getkin/kin-openapi/openapi3"
+	"github.com/oasdiff/oasdiff/checker/location"
+	"github.com/oasdiff/oasdiff/checker/schemawalk"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -51,10 +53,9 @@ func RequestPropertyUpdatedCheck(diffReport *diff.Diff, operationsSources *diff.
 			result = append(result, info.newChange(id, nil, comment).WithSources(nil, nil))
 		}
 
-		// checkDeletedPropertiesDiff / checkAddedPropertiesDiff handle the
-		// added/removed property sides — different from info.walkProperties,
-		// which delegates to checkModifiedPropertiesDiff. Used directly here.
-		checkDeletedPropertiesDiff(
+		// info.walkProperties reports modified properties only, so the added
+		// and removed ones are walked here.
+		schemawalk.DeletedProperties(
 			info.schemaDiff,
 			func(propertyPath string, propertyName string, propertyItem *openapi3.Schema, parent *diff.SchemaDiff, underAllOf bool) {
 				if propertyItem.ReadOnly {
@@ -69,23 +70,23 @@ func RequestPropertyUpdatedCheck(diffReport *diff.Diff, operationsSources *diff.
 					return
 				}
 
-				baseSource := propertySource(operationsSources, info.operationItem.Base, propertyItem)
+				baseSource := location.PropertySource(operationsSources, info.operationItem.Base, propertyItem)
 				result = append(result, info.newChange(
 					RequestPropertyRemovedId,
-					[]any{propertyFullName(propertyPath, propertyName)},
+					[]any{schemawalk.PropertyFullName(propertyPath, propertyName)},
 					"",
-				).WithSchema(parent).WithDisclaimers(allOfDisclaimers(underAllOf, nil)).WithSources(baseSource, nil))
+				).WithSchema(info.schemaDiff, parent, schemawalk.PropertyFullName(propertyPath, propertyName)).WithDisclaimers(allOfDisclaimers(underAllOf, nil)).WithSources(baseSource, nil))
 			})
 
-		checkAddedPropertiesDiff(
+		schemawalk.AddedProperties(
 			info.schemaDiff,
 			func(propertyPath string, propertyName string, propertyItem *openapi3.Schema, parent *diff.SchemaDiff, underAllOf bool) {
 				if propertyItem.ReadOnly {
 					return
 				}
 
-				propName := propertyFullName(propertyPath, propertyName)
-				revisionSource := propertySource(operationsSources, info.operationItem.Revision, propertyItem)
+				propName := schemawalk.PropertyFullName(propertyPath, propertyName)
+				revisionSource := location.PropertySource(operationsSources, info.operationItem.Revision, propertyItem)
 
 				if slices.Contains(parent.Revision.Required, propertyName) {
 					if propertyItem.Default == nil {
@@ -93,20 +94,20 @@ func RequestPropertyUpdatedCheck(diffReport *diff.Diff, operationsSources *diff.
 							NewRequiredRequestPropertyId,
 							[]any{propName},
 							"",
-						).WithSchema(parent).WithDisclaimers(allOfDisclaimers(underAllOf, nil)).WithSources(nil, revisionSource))
+						).WithSchema(info.schemaDiff, parent, schemawalk.PropertyFullName(propertyPath, propertyName)).WithDisclaimers(allOfDisclaimers(underAllOf, nil)).WithSources(nil, revisionSource))
 					} else {
 						result = append(result, info.newChange(
 							NewRequiredRequestPropertyWithDefaultId,
 							[]any{propName},
 							RequiredRequestPropertyWithDefaultCommentId,
-						).WithSchema(parent).WithDisclaimers(allOfDisclaimers(underAllOf, nil)).WithSources(nil, revisionSource))
+						).WithSchema(info.schemaDiff, parent, schemawalk.PropertyFullName(propertyPath, propertyName)).WithDisclaimers(allOfDisclaimers(underAllOf, nil)).WithSources(nil, revisionSource))
 					}
 				} else {
 					result = append(result, info.newChange(
 						NewOptionalRequestPropertyId,
 						[]any{propName},
 						"",
-					).WithSchema(parent).WithDisclaimers(allOfDisclaimers(underAllOf, nil)).WithSources(nil, revisionSource))
+					).WithSchema(info.schemaDiff, parent, schemawalk.PropertyFullName(propertyPath, propertyName)).WithDisclaimers(allOfDisclaimers(underAllOf, nil)).WithSources(nil, revisionSource))
 				}
 			})
 	})
diff --git a/checker/check_request_property_write_only_read_only.go b/checker/check_request_property_write_only_read_only.go
index 0402d626..6b951115 100644
--- a/checker/check_request_property_write_only_read_only.go
+++ b/checker/check_request_property_write_only_read_only.go
@@ -3,6 +3,8 @@ package checker
 import (
 	"slices"
 
+	"github.com/oasdiff/oasdiff/checker/location"
+	"github.com/oasdiff/oasdiff/checker/schemawalk"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -27,10 +29,10 @@ func RequestPropertyWriteOnlyReadOnlyCheck(diffReport *diff.Diff, operationsSour
 				return
 			}
 			required := slices.Contains(p.parent.Base.Required, p.propertyName)
-			propName := propertyFullName(p.propertyPath, p.propertyName)
+			propName := schemawalk.PropertyFullName(p.propertyPath, p.propertyName)
 
 			if writeOnlyDiff := p.propertyDiff.WriteOnlyDiff; writeOnlyDiff != nil {
-				propBaseSource, propRevisionSource := SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "writeOnly")
+				propBaseSource, propRevisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "writeOnly")
 				var id string
 				if required {
 					id = RequestRequiredPropertyBecameNonWriteOnlyCheckId
@@ -51,7 +53,7 @@ func RequestPropertyWriteOnlyReadOnlyCheck(diffReport *diff.Diff, operationsSour
 			}
 
 			if readOnlyDiff := p.propertyDiff.ReadOnlyDiff; readOnlyDiff != nil {
-				propBaseSource, propRevisionSource := SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "readOnly")
+				propBaseSource, propRevisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "readOnly")
 				var id string
 				if required {
 					id = RequestRequiredPropertyBecameNonReadOnlyCheckId
diff --git a/checker/check_request_property_x_extensible_enum_value_removed.go b/checker/check_request_property_x_extensible_enum_value_removed.go
index 2285c613..17889cae 100644
--- a/checker/check_request_property_x_extensible_enum_value_removed.go
+++ b/checker/check_request_property_x_extensible_enum_value_removed.go
@@ -3,6 +3,8 @@ package checker
 import (
 	"slices"
 
+	"github.com/oasdiff/oasdiff/checker/location"
+	"github.com/oasdiff/oasdiff/checker/schemawalk"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -51,10 +53,10 @@ func RequestPropertyXExtensibleEnumValueRemovedCheck(diffReport *diff.Diff, oper
 			}
 
 			for _, enumVal := range deletedVals {
-				baseSource, revisionSource := SchemaDeletedItemSources(operationsSources, info.operationItem, p.propertyDiff, diff.XExtensibleEnumExtension, enumVal)
+				baseSource, revisionSource := location.SchemaDeletedItemSources(operationsSources, info.operationItem, p.propertyDiff, diff.XExtensibleEnumExtension, enumVal)
 				result = append(result, p.newChange(
 					RequestPropertyXExtensibleEnumValueRemovedId,
-					[]any{enumVal, propertyFullName(p.propertyPath, p.propertyName)},
+					[]any{enumVal, schemawalk.PropertyFullName(p.propertyPath, p.propertyName)},
 					"",
 				).WithSources(baseSource, revisionSource))
 			}
diff --git a/checker/check_response_discriminator_updated.go b/checker/check_response_discriminator_updated.go
index e5e16343..f18bd003 100644
--- a/checker/check_response_discriminator_updated.go
+++ b/checker/check_response_discriminator_updated.go
@@ -1,6 +1,8 @@
 package checker
 
 import (
+	"github.com/oasdiff/oasdiff/checker/location"
+	"github.com/oasdiff/oasdiff/checker/schemawalk"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -23,7 +25,7 @@ func ResponseDiscriminatorUpdatedCheck(diffReport *diff.Diff, operationsSources
 	result := make(Changes, 0)
 
 	walkModifiedResponseSchemas(diffReport, operationsSources, config, func(info mediaTypeInfo) {
-		baseSource, revisionSource := SchemaFieldSources(operationsSources, info.operationItem, info.schemaDiff, "discriminator")
+		baseSource, revisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, info.schemaDiff, "discriminator")
 		appendResultItem := func(messageId string, a ...any) {
 			result = append(result, info.newChange(messageId, a, "").
 				WithSources(baseSource, revisionSource))
@@ -36,7 +38,7 @@ func ResponseDiscriminatorUpdatedCheck(diffReport *diff.Diff, operationsSources
 			appendResultItem)
 
 		info.walkProperties(func(p propertyInfo) {
-			propBaseSource, propRevisionSource := SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "discriminator")
+			propBaseSource, propRevisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "discriminator")
 			propAppendResultItem := func(messageId string, a ...any) {
 				result = append(result, p.newChange(messageId, a, "").
 					WithSources(propBaseSource, propRevisionSource))
@@ -44,7 +46,7 @@ func ResponseDiscriminatorUpdatedCheck(diffReport *diff.Diff, operationsSources
 			processDiscriminatorDiff(
 				p.propertyDiff.DiscriminatorDiff,
 				info.responseStatus,
-				propertyFullName(p.propertyPath, p.propertyName),
+				schemawalk.PropertyFullName(p.propertyPath, p.propertyName),
 				propAppendResultItem)
 		})
 	})
diff --git a/checker/check_response_header_added.go b/checker/check_response_header_added.go
index 279012ef..def80ec5 100644
--- a/checker/check_response_header_added.go
+++ b/checker/check_response_header_added.go
@@ -1,6 +1,7 @@
 package checker
 
 import (
+	"github.com/oasdiff/oasdiff/checker/location"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -38,7 +39,7 @@ func ResponseHeaderAddedCheck(diffReport *diff.Diff, operationsSources *diff.Ope
 						continue
 					}
 					header := responseDiff.Revision.Headers[headerName].Value
-					revisionSource := NewSourceFromOrigin(operationsSources, operationItem.Revision, header.Origin)
+					revisionSource := location.NewSourceFromOrigin(operationsSources, operationItem.Revision, header.Origin)
 					result = append(result, opInfo.NewApiChange(
 						ResponseHeaderAddedId,
 						[]any{headerName, responseStatus},
diff --git a/checker/check_response_header_became_nullable.go b/checker/check_response_header_became_nullable.go
index d1fb27c9..f4007790 100644
--- a/checker/check_response_header_became_nullable.go
+++ b/checker/check_response_header_became_nullable.go
@@ -1,6 +1,7 @@
 package checker
 
 import (
+	"github.com/oasdiff/oasdiff/checker/location"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -18,7 +19,7 @@ func ResponseHeaderBecameNullableCheck(diffReport *diff.Diff, operationsSources
 	result := make(Changes, 0)
 	walkModifiedResponseHeaders(diffReport, operationsSources, config, func(h headerInfo) {
 		if id := nullabilityChangeId(h.headerDiff.SchemaDiff, ResponseHeaderBecameNullableId, ResponseHeaderBecameNotNullableId); id != "" {
-			baseSource, revisionSource := headerSources(operationsSources, h.opInfo.methodDiff, h.responseDiff, h.name)
+			baseSource, revisionSource := location.HeaderSources(operationsSources, h.opInfo.methodDiff, h.responseDiff, h.name)
 			result = append(result, h.opInfo.NewApiChange(
 				id,
 				[]any{h.name, h.responseStatus},
diff --git a/checker/check_response_header_became_optional.go b/checker/check_response_header_became_optional.go
index e54c755a..ec0abdb7 100644
--- a/checker/check_response_header_became_optional.go
+++ b/checker/check_response_header_became_optional.go
@@ -1,6 +1,7 @@
 package checker
 
 import (
+	"github.com/oasdiff/oasdiff/checker/location"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -19,7 +20,7 @@ func ResponseHeaderBecameOptionalCheck(diffReport *diff.Diff, operationsSources
 			return
 		}
 
-		baseSource, revisionSource := headerSources(operationsSources, h.opInfo.methodDiff, h.responseDiff, h.name)
+		baseSource, revisionSource := location.HeaderSources(operationsSources, h.opInfo.methodDiff, h.responseDiff, h.name)
 		result = append(result, h.opInfo.NewApiChange(
 			ResponseHeaderBecameOptionalId,
 			[]any{h.name, h.responseStatus},
diff --git a/checker/check_response_header_removed.go b/checker/check_response_header_removed.go
index e7f255a3..88d0120f 100644
--- a/checker/check_response_header_removed.go
+++ b/checker/check_response_header_removed.go
@@ -1,6 +1,7 @@
 package checker
 
 import (
+	"github.com/oasdiff/oasdiff/checker/location"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -36,7 +37,7 @@ func ResponseHeaderRemovedCheck(diffReport *diff.Diff, operationsSources *diff.O
 						continue
 					}
 					header := responseDiff.Base.Headers[headerName].Value
-					baseSource := NewSourceFromOrigin(operationsSources, operationItem.Base, header.Origin)
+					baseSource := location.NewSourceFromOrigin(operationsSources, operationItem.Base, header.Origin)
 					required := header.Required
 					if required {
 						result = append(result, opInfo.NewApiChange(
diff --git a/checker/check_response_header_type_changed.go b/checker/check_response_header_type_changed.go
index cce79ad7..80918f15 100644
--- a/checker/check_response_header_type_changed.go
+++ b/checker/check_response_header_type_changed.go
@@ -1,6 +1,7 @@
 package checker
 
 import (
+	"github.com/oasdiff/oasdiff/checker/location"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -51,12 +52,12 @@ func ResponseHeaderTypeChangedCheck(diffReport *diff.Diff, operationsSources *di
 		id, comment := responseTypeChangeId(typeDiff, formatDiff, false, ResponseHeaderTypeCompatibleCommentId, schemaDiff,
 			ResponseHeaderTypeSpecializedId, ResponseHeaderTypeCompatibleId, ResponseHeaderTypeGeneralizedId, ResponseHeaderTypeChangedId)
 
-		baseSource, revisionSource := headerSources(operationsSources, h.opInfo.methodDiff, h.responseDiff, h.name)
+		baseSource, revisionSource := location.HeaderSources(operationsSources, h.opInfo.methodDiff, h.responseDiff, h.name)
 		result = append(result, h.opInfo.NewApiChange(
 			id,
 			[]any{h.name, getTypeFormatDimension(schemaDiff), getBaseTypeFormat(schemaDiff), getRevisionTypeFormat(schemaDiff), h.responseStatus},
 			comment,
-		).WithSchema(schemaDiff).WithSources(baseSource, revisionSource))
+		).WithSchema(schemaDiff, schemaDiff, "").WithSources(baseSource, revisionSource))
 	})
 	return result
 }
diff --git a/checker/check_response_mediatype_enum_value_removed.go b/checker/check_response_mediatype_enum_value_removed.go
index f4839f52..0f4a1cd5 100644
--- a/checker/check_response_mediatype_enum_value_removed.go
+++ b/checker/check_response_mediatype_enum_value_removed.go
@@ -3,6 +3,7 @@ package checker
 import (
 	"fmt"
 
+	"github.com/oasdiff/oasdiff/checker/location"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -19,7 +20,7 @@ func ResponseMediaTypeEnumValueRemovedCheck(diffReport *diff.Diff, operationsSou
 			return
 		}
 		for _, enumVal := range enumDiff.Deleted {
-			baseSource, revisionSource := SchemaDeletedItemSources(operationsSources, info.operationItem, info.schemaDiff, "enum", fmt.Sprintf("%v", enumVal))
+			baseSource, revisionSource := location.SchemaDeletedItemSources(operationsSources, info.operationItem, info.schemaDiff, "enum", fmt.Sprintf("%v", enumVal))
 			result = append(result, info.newChange(ResponseMediaTypeEnumValueRemovedId, []any{info.mediaType, enumVal}, "").
 				WithSources(baseSource, revisionSource))
 		}
diff --git a/checker/check_response_mediatype_name_updated.go b/checker/check_response_mediatype_name_updated.go
index 2da6a64e..5fa959c4 100644
--- a/checker/check_response_mediatype_name_updated.go
+++ b/checker/check_response_mediatype_name_updated.go
@@ -1,6 +1,7 @@
 package checker
 
 import (
+	"github.com/oasdiff/oasdiff/checker/location"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -47,7 +48,7 @@ func ResponseMediaTypeNameUpdatedCheck(diffReport *diff.Diff, operationsSources
 
 					fromMediaType, _ := mediaType.NameDiff.NameDiff.From.(string)
 					toMediaType, _ := mediaType.NameDiff.NameDiff.To.(string)
-					baseSource, revisionSource := responseMediaTypeNameSources(operationsSources, operationItem, responsesDiff, fromMediaType, toMediaType)
+					baseSource, revisionSource := location.ResponseMediaTypeNameSources(operationsSources, operationItem, responsesDiff, fromMediaType, toMediaType)
 
 					// A difference in the media type parameters, classified by
 					// what happened: a parameter appearing narrows what the
diff --git a/checker/check_response_mediatype_updated.go b/checker/check_response_mediatype_updated.go
index 526a17c2..6a5781bf 100644
--- a/checker/check_response_mediatype_updated.go
+++ b/checker/check_response_mediatype_updated.go
@@ -1,6 +1,7 @@
 package checker
 
 import (
+	"github.com/oasdiff/oasdiff/checker/location"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -31,7 +32,7 @@ func ResponseMediaTypeUpdatedCheck(diffReport *diff.Diff, operationsSources *dif
 					continue
 				}
 				for _, mediaType := range responsesDiff.ContentDiff.MediaTypeDeleted {
-					baseSource := mediaTypeSource(operationsSources, operationItem.Base, responsesDiff.Base, mediaType)
+					baseSource := location.MediaTypeSource(operationsSources, operationItem.Base, responsesDiff.Base, mediaType)
 					result = append(result, opInfo.NewApiChange(
 						ResponseMediaTypeRemovedId,
 						[]any{mediaType, responseStatus},
@@ -39,7 +40,7 @@ func ResponseMediaTypeUpdatedCheck(diffReport *diff.Diff, operationsSources *dif
 					).WithSources(baseSource, nil))
 				}
 				for _, mediaType := range responsesDiff.ContentDiff.MediaTypeAdded {
-					revisionSource := mediaTypeSource(operationsSources, operationItem.Revision, responsesDiff.Revision, mediaType)
+					revisionSource := location.MediaTypeSource(operationsSources, operationItem.Revision, responsesDiff.Revision, mediaType)
 					result = append(result, opInfo.NewApiChange(
 						ResponseMediaTypeAddedId,
 						[]any{mediaType, responseStatus},
diff --git a/checker/check_response_optional_property_updated.go b/checker/check_response_optional_property_updated.go
index 45954ec7..81d7ed80 100644
--- a/checker/check_response_optional_property_updated.go
+++ b/checker/check_response_optional_property_updated.go
@@ -4,6 +4,8 @@ import (
 	"slices"
 
 	"github.com/getkin/kin-openapi/openapi3"
+	"github.com/oasdiff/oasdiff/checker/location"
+	"github.com/oasdiff/oasdiff/checker/schemawalk"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -18,11 +20,9 @@ func ResponseOptionalPropertyUpdatedCheck(diffReport *diff.Diff, operationsSourc
 	result := make(Changes, 0)
 
 	walkModifiedResponseSchemas(diffReport, operationsSources, config, func(info mediaTypeInfo) {
-		// checkDeletedPropertiesDiff / checkAddedPropertiesDiff handle the
-		// added/removed property sides; info.walkProperties only delegates
-		// to checkModifiedPropertiesDiff so the primitives are called
-		// directly inside the walker callback.
-		checkDeletedPropertiesDiff(
+		// info.walkProperties reports modified properties only, so the added
+		// and removed ones are walked here.
+		schemawalk.DeletedProperties(
 			info.schemaDiff,
 			func(propertyPath string, propertyName string, propertyItem *openapi3.Schema, parent *diff.SchemaDiff, underAllOf bool) {
 				if slices.Contains(parent.Base.Required, propertyName) {
@@ -42,15 +42,15 @@ func ResponseOptionalPropertyUpdatedCheck(diffReport *diff.Diff, operationsSourc
 				if propertyItem.WriteOnly {
 					id = ResponseOptionalWriteOnlyPropertyRemovedId
 				}
-				baseSource := propertySource(operationsSources, info.operationItem.Base, propertyItem)
+				baseSource := location.PropertySource(operationsSources, info.operationItem.Base, propertyItem)
 				result = append(result, info.newChange(
 					id,
-					[]any{propertyFullName(propertyPath, propertyName), info.responseStatus},
+					[]any{schemawalk.PropertyFullName(propertyPath, propertyName), info.responseStatus},
 					"",
-				).WithSchema(parent).WithDisclaimers(allOfDisclaimers(underAllOf, nil)).WithSources(baseSource, nil))
+				).WithSchema(info.schemaDiff, parent, schemawalk.PropertyFullName(propertyPath, propertyName)).WithDisclaimers(allOfDisclaimers(underAllOf, nil)).WithSources(baseSource, nil))
 			})
 
-		checkAddedPropertiesDiff(
+		schemawalk.AddedProperties(
 			info.schemaDiff,
 			func(propertyPath string, propertyName string, propertyItem *openapi3.Schema, parent *diff.SchemaDiff, underAllOf bool) {
 				if slices.Contains(parent.Revision.Required, propertyName) {
@@ -61,12 +61,12 @@ func ResponseOptionalPropertyUpdatedCheck(diffReport *diff.Diff, operationsSourc
 				if propertyItem.WriteOnly {
 					id = ResponseOptionalWriteOnlyPropertyAddedId
 				}
-				revisionSource := propertySource(operationsSources, info.operationItem.Revision, propertyItem)
+				revisionSource := location.PropertySource(operationsSources, info.operationItem.Revision, propertyItem)
 				result = append(result, info.newChange(
 					id,
-					[]any{propertyFullName(propertyPath, propertyName), info.responseStatus},
+					[]any{schemawalk.PropertyFullName(propertyPath, propertyName), info.responseStatus},
 					"",
-				).WithSchema(parent).WithDisclaimers(allOfDisclaimers(underAllOf, nil)).WithSources(nil, revisionSource))
+				).WithSchema(info.schemaDiff, parent, schemawalk.PropertyFullName(propertyPath, propertyName)).WithDisclaimers(allOfDisclaimers(underAllOf, nil)).WithSources(nil, revisionSource))
 			})
 	})
 
diff --git a/checker/check_response_optional_property_write_only_read_only.go b/checker/check_response_optional_property_write_only_read_only.go
index 6587f26a..ea2b599b 100644
--- a/checker/check_response_optional_property_write_only_read_only.go
+++ b/checker/check_response_optional_property_write_only_read_only.go
@@ -3,6 +3,8 @@ package checker
 import (
 	"slices"
 
+	"github.com/oasdiff/oasdiff/checker/location"
+	"github.com/oasdiff/oasdiff/checker/schemawalk"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -27,10 +29,10 @@ func ResponseOptionalPropertyWriteOnlyReadOnlyCheck(diffReport *diff.Diff, opera
 				return
 			}
 
-			propName := propertyFullName(p.propertyPath, p.propertyName)
+			propName := schemawalk.PropertyFullName(p.propertyPath, p.propertyName)
 
 			if writeOnlyDiff := p.propertyDiff.WriteOnlyDiff; writeOnlyDiff != nil {
-				propBaseSource, propRevisionSource := SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "writeOnly")
+				propBaseSource, propRevisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "writeOnly")
 				id := ResponseOptionalPropertyBecameNonWriteOnlyId
 				if writeOnlyDiff.To == true {
 					id = ResponseOptionalPropertyBecameWriteOnlyId
@@ -43,7 +45,7 @@ func ResponseOptionalPropertyWriteOnlyReadOnlyCheck(diffReport *diff.Diff, opera
 			}
 
 			if readOnlyDiff := p.propertyDiff.ReadOnlyDiff; readOnlyDiff != nil {
-				propBaseSource, propRevisionSource := SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "readOnly")
+				propBaseSource, propRevisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "readOnly")
 				id := ResponseOptionalPropertyBecameNonReadOnlyId
 				if readOnlyDiff.To == true {
 					id = ResponseOptionalPropertyBecameReadOnlyId
diff --git a/checker/check_response_pattern_added_or_changed.go b/checker/check_response_pattern_added_or_changed.go
index bad60c90..98bb285d 100644
--- a/checker/check_response_pattern_added_or_changed.go
+++ b/checker/check_response_pattern_added_or_changed.go
@@ -1,6 +1,8 @@
 package checker
 
 import (
+	"github.com/oasdiff/oasdiff/checker/location"
+	"github.com/oasdiff/oasdiff/checker/schemawalk"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -20,8 +22,8 @@ func ResponsePatternAddedOrChangedCheck(diffReport *diff.Diff, operationsSources
 				return
 			}
 
-			propBaseSource, propRevisionSource := SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "pattern")
-			propName := propertyFullName(p.propertyPath, p.propertyName)
+			propBaseSource, propRevisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "pattern")
+			propName := schemawalk.PropertyFullName(p.propertyPath, p.propertyName)
 
 			id := ResponsePropertyPatternChangedId
 			args := []any{propName, patternDiff.From, patternDiff.To, info.responseStatus}
diff --git a/checker/check_response_property_all_of_updated.go b/checker/check_response_property_all_of_updated.go
index 4b3c5f12..cb1dd6e1 100644
--- a/checker/check_response_property_all_of_updated.go
+++ b/checker/check_response_property_all_of_updated.go
@@ -1,6 +1,8 @@
 package checker
 
 import (
+	"github.com/oasdiff/oasdiff/checker/location"
+	"github.com/oasdiff/oasdiff/checker/schemawalk"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -22,24 +24,24 @@ func ResponsePropertyAllOfUpdatedCheck(diffReport *diff.Diff, operationsSources
 		if info.schemaDiff.AllOfDiff != nil {
 			added, annotationOnlyAdded := splitSubschemasByAnnotationOnly(info.schemaDiff.AllOfDiff.Added, info.schemaDiff.Revision.AllOf)
 			if len(added) > 0 {
-				baseSource, revisionSource := SubschemaSources(operationsSources, info.operationItem, info.schemaDiff, "allOf", -1, added[0].Index)
+				baseSource, revisionSource := location.SubschemaSources(operationsSources, info.operationItem, info.schemaDiff, "allOf", -1, added[0].Index)
 				result = append(result, info.newChange(ResponseBodyAllOfAddedId, []any{added.String(), info.responseStatus}, "").
 					WithSources(baseSource, revisionSource))
 			}
 			if len(annotationOnlyAdded) > 0 {
-				baseSource, revisionSource := SubschemaSources(operationsSources, info.operationItem, info.schemaDiff, "allOf", -1, annotationOnlyAdded[0].Index)
+				baseSource, revisionSource := location.SubschemaSources(operationsSources, info.operationItem, info.schemaDiff, "allOf", -1, annotationOnlyAdded[0].Index)
 				result = append(result, info.newChange(ResponseBodyAllOfAddedAnnotationOnlyId, []any{annotationOnlyAdded.String(), info.responseStatus}, "").
 					WithSources(baseSource, revisionSource))
 			}
 
 			deleted, annotationOnlyDeleted := splitSubschemasByAnnotationOnly(info.schemaDiff.AllOfDiff.Deleted, info.schemaDiff.Base.AllOf)
 			if len(deleted) > 0 {
-				baseSource, revisionSource := SubschemaSources(operationsSources, info.operationItem, info.schemaDiff, "allOf", deleted[0].Index, -1)
+				baseSource, revisionSource := location.SubschemaSources(operationsSources, info.operationItem, info.schemaDiff, "allOf", deleted[0].Index, -1)
 				result = append(result, info.newChange(ResponseBodyAllOfRemovedId, []any{deleted.String(), info.responseStatus}, "").
 					WithSources(baseSource, revisionSource))
 			}
 			if len(annotationOnlyDeleted) > 0 {
-				baseSource, revisionSource := SubschemaSources(operationsSources, info.operationItem, info.schemaDiff, "allOf", annotationOnlyDeleted[0].Index, -1)
+				baseSource, revisionSource := location.SubschemaSources(operationsSources, info.operationItem, info.schemaDiff, "allOf", annotationOnlyDeleted[0].Index, -1)
 				result = append(result, info.newChange(ResponseBodyAllOfRemovedAnnotationOnlyId, []any{annotationOnlyDeleted.String(), info.responseStatus}, "").
 					WithSources(baseSource, revisionSource))
 			}
@@ -49,28 +51,28 @@ func ResponsePropertyAllOfUpdatedCheck(diffReport *diff.Diff, operationsSources
 			if p.propertyDiff.AllOfDiff == nil {
 				return
 			}
-			propName := propertyFullName(p.propertyPath, p.propertyName)
+			propName := schemawalk.PropertyFullName(p.propertyPath, p.propertyName)
 
 			added, annotationOnlyAdded := splitSubschemasByAnnotationOnly(p.propertyDiff.AllOfDiff.Added, p.propertyDiff.Revision.AllOf)
 			if len(added) > 0 {
-				propBaseSource, propRevisionSource := SubschemaSources(operationsSources, info.operationItem, p.propertyDiff, "allOf", -1, added[0].Index)
+				propBaseSource, propRevisionSource := location.SubschemaSources(operationsSources, info.operationItem, p.propertyDiff, "allOf", -1, added[0].Index)
 				result = append(result, p.newChange(ResponsePropertyAllOfAddedId, []any{added.String(), propName, info.responseStatus}, "").
 					WithSources(propBaseSource, propRevisionSource))
 			}
 			if len(annotationOnlyAdded) > 0 {
-				propBaseSource, propRevisionSource := SubschemaSources(operationsSources, info.operationItem, p.propertyDiff, "allOf", -1, annotationOnlyAdded[0].Index)
+				propBaseSource, propRevisionSource := location.SubschemaSources(operationsSources, info.operationItem, p.propertyDiff, "allOf", -1, annotationOnlyAdded[0].Index)
 				result = append(result, p.newChange(ResponsePropertyAllOfAddedAnnotationOnlyId, []any{annotationOnlyAdded.String(), propName, info.responseStatus}, "").
 					WithSources(propBaseSource, propRevisionSource))
 			}
 
 			deleted, annotationOnlyDeleted := splitSubschemasByAnnotationOnly(p.propertyDiff.AllOfDiff.Deleted, p.propertyDiff.Base.AllOf)
 			if len(deleted) > 0 {
-				propBaseSource, propRevisionSource := SubschemaSources(operationsSources, info.operationItem, p.propertyDiff, "allOf", deleted[0].Index, -1)
+				propBaseSource, propRevisionSource := location.SubschemaSources(operationsSources, info.operationItem, p.propertyDiff, "allOf", deleted[0].Index, -1)
 				result = append(result, p.newChange(ResponsePropertyAllOfRemovedId, []any{deleted.String(), propName, info.responseStatus}, "").
 					WithSources(propBaseSource, propRevisionSource))
 			}
 			if len(annotationOnlyDeleted) > 0 {
-				propBaseSource, propRevisionSource := SubschemaSources(operationsSources, info.operationItem, p.propertyDiff, "allOf", annotationOnlyDeleted[0].Index, -1)
+				propBaseSource, propRevisionSource := location.SubschemaSources(operationsSources, info.operationItem, p.propertyDiff, "allOf", annotationOnlyDeleted[0].Index, -1)
 				result = append(result, p.newChange(ResponsePropertyAllOfRemovedAnnotationOnlyId, []any{annotationOnlyDeleted.String(), propName, info.responseStatus}, "").
 					WithSources(propBaseSource, propRevisionSource))
 			}
diff --git a/checker/check_response_property_any_of_updated.go b/checker/check_response_property_any_of_updated.go
index dbc729f3..a16f5ff7 100644
--- a/checker/check_response_property_any_of_updated.go
+++ b/checker/check_response_property_any_of_updated.go
@@ -1,6 +1,8 @@
 package checker
 
 import (
+	"github.com/oasdiff/oasdiff/checker/location"
+	"github.com/oasdiff/oasdiff/checker/schemawalk"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -17,12 +19,12 @@ func ResponsePropertyAnyOfUpdatedCheck(diffReport *diff.Diff, operationsSources
 	walkModifiedResponseSchemas(diffReport, operationsSources, config, func(info mediaTypeInfo) {
 		if info.schemaDiff.AnyOfDiff != nil {
 			if added := info.schemaDiff.AnyOfDiff.Added; len(added) > 0 {
-				baseSource, revisionSource := SubschemaSources(operationsSources, info.operationItem, info.schemaDiff, "anyOf", -1, added[0].Index)
+				baseSource, revisionSource := location.SubschemaSources(operationsSources, info.operationItem, info.schemaDiff, "anyOf", -1, added[0].Index)
 				result = append(result, info.newChange(ResponseBodyAnyOfAddedId, []any{added.String(), info.responseStatus}, "").
 					WithSources(baseSource, revisionSource))
 			}
 			if deleted := info.schemaDiff.AnyOfDiff.Deleted; len(deleted) > 0 {
-				baseSource, revisionSource := SubschemaSources(operationsSources, info.operationItem, info.schemaDiff, "anyOf", deleted[0].Index, -1)
+				baseSource, revisionSource := location.SubschemaSources(operationsSources, info.operationItem, info.schemaDiff, "anyOf", deleted[0].Index, -1)
 				result = append(result, info.newChange(ResponseBodyAnyOfRemovedId, []any{deleted.String(), info.responseStatus}, "").
 					WithSources(baseSource, revisionSource))
 			}
@@ -32,15 +34,15 @@ func ResponsePropertyAnyOfUpdatedCheck(diffReport *diff.Diff, operationsSources
 			if p.propertyDiff.AnyOfDiff == nil {
 				return
 			}
-			propName := propertyFullName(p.propertyPath, p.propertyName)
+			propName := schemawalk.PropertyFullName(p.propertyPath, p.propertyName)
 
 			if added := p.propertyDiff.AnyOfDiff.Added; len(added) > 0 {
-				propBaseSource, propRevisionSource := SubschemaSources(operationsSources, info.operationItem, p.propertyDiff, "anyOf", -1, added[0].Index)
+				propBaseSource, propRevisionSource := location.SubschemaSources(operationsSources, info.operationItem, p.propertyDiff, "anyOf", -1, added[0].Index)
 				result = append(result, p.newChange(ResponsePropertyAnyOfAddedId, []any{added.String(), propName, info.responseStatus}, "").
 					WithSources(propBaseSource, propRevisionSource))
 			}
 			if deleted := p.propertyDiff.AnyOfDiff.Deleted; len(deleted) > 0 {
-				propBaseSource, propRevisionSource := SubschemaSources(operationsSources, info.operationItem, p.propertyDiff, "anyOf", deleted[0].Index, -1)
+				propBaseSource, propRevisionSource := location.SubschemaSources(operationsSources, info.operationItem, p.propertyDiff, "anyOf", deleted[0].Index, -1)
 				result = append(result, p.newChange(ResponsePropertyAnyOfRemovedId, []any{deleted.String(), propName, info.responseStatus}, "").
 					WithSources(propBaseSource, propRevisionSource))
 			}
diff --git a/checker/check_response_property_became_nuallable.go b/checker/check_response_property_became_nuallable.go
index e854571c..7e075603 100644
--- a/checker/check_response_property_became_nuallable.go
+++ b/checker/check_response_property_became_nuallable.go
@@ -1,6 +1,8 @@
 package checker
 
 import (
+	"github.com/oasdiff/oasdiff/checker/location"
+	"github.com/oasdiff/oasdiff/checker/schemawalk"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -16,17 +18,17 @@ func ResponsePropertyBecameNullableCheck(diffReport *diff.Diff, operationsSource
 
 	walkModifiedResponseSchemas(diffReport, operationsSources, config, func(info mediaTypeInfo) {
 		if id := nullabilityChangeId(info.schemaDiff, ResponseBodyBecameNullableId, ResponseBodyBecameNotNullableId); id != "" {
-			baseSource, revisionSource := SchemaFieldSources(operationsSources, info.operationItem, info.schemaDiff, "nullable")
+			baseSource, revisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, info.schemaDiff, "nullable")
 			result = append(result, info.newChange(id, nil, "").
 				WithSources(baseSource, revisionSource))
 		}
 
 		info.walkProperties(func(p propertyInfo) {
 			if id := nullabilityChangeId(p.propertyDiff, ResponsePropertyBecameNullableId, ResponsePropertyBecameNotNullableId); id != "" {
-				propBaseSource, propRevisionSource := SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "nullable")
+				propBaseSource, propRevisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "nullable")
 				result = append(result, p.newChange(
 					id,
-					[]any{propertyFullName(p.propertyPath, p.propertyName), info.responseStatus},
+					[]any{schemawalk.PropertyFullName(p.propertyPath, p.propertyName), info.responseStatus},
 					"",
 				).WithSources(propBaseSource, propRevisionSource))
 			}
diff --git a/checker/check_response_property_became_optional.go b/checker/check_response_property_became_optional.go
index 4bfc48cf..2e14e9f1 100644
--- a/checker/check_response_property_became_optional.go
+++ b/checker/check_response_property_became_optional.go
@@ -1,6 +1,8 @@
 package checker
 
 import (
+	"github.com/oasdiff/oasdiff/checker/location"
+	"github.com/oasdiff/oasdiff/checker/schemawalk"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -24,7 +26,7 @@ func ResponsePropertyBecameOptionalCheck(diffReport *diff.Diff, operationsSource
 					id = ResponseWriteOnlyPropertyBecameOptionalId
 				}
 
-				baseSource, revisionSource := SchemaDeletedItemSources(operationsSources, info.operationItem, info.schemaDiff, "required", changedRequiredPropertyName)
+				baseSource, revisionSource := location.SchemaDeletedItemSources(operationsSources, info.operationItem, info.schemaDiff, "required", changedRequiredPropertyName)
 				result = append(result, info.newChange(
 					id,
 					[]any{changedRequiredPropertyName, info.responseStatus},
@@ -55,10 +57,10 @@ func ResponsePropertyBecameOptionalCheck(diffReport *diff.Diff, operationsSource
 					id = ResponseWriteOnlyPropertyBecameOptionalId
 				}
 
-				propBaseSource, propRevisionSource := SchemaDeletedItemSources(operationsSources, info.operationItem, p.propertyDiff, "required", changedRequiredPropertyName)
+				propBaseSource, propRevisionSource := location.SchemaDeletedItemSources(operationsSources, info.operationItem, p.propertyDiff, "required", changedRequiredPropertyName)
 				result = append(result, p.newChange(
 					id,
-					[]any{propertyFullName(p.propertyPath, propertyFullName(p.propertyName, changedRequiredPropertyName)), info.responseStatus},
+					[]any{schemawalk.PropertyFullName(p.propertyPath, schemawalk.PropertyFullName(p.propertyName, changedRequiredPropertyName)), info.responseStatus},
 					"",
 				).WithSources(propBaseSource, propRevisionSource))
 			}
diff --git a/checker/check_response_property_became_required.go b/checker/check_response_property_became_required.go
index 1203eb04..315ac15f 100644
--- a/checker/check_response_property_became_required.go
+++ b/checker/check_response_property_became_required.go
@@ -1,6 +1,8 @@
 package checker
 
 import (
+	"github.com/oasdiff/oasdiff/checker/location"
+	"github.com/oasdiff/oasdiff/checker/schemawalk"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -28,10 +30,10 @@ func ResponsePropertyBecameRequiredCheck(diffReport *diff.Diff, operationsSource
 					id = ResponseWriteOnlyPropertyBecameRequiredId
 				}
 
-				baseSource, revisionSource := SchemaAddedItemSources(operationsSources, info.operationItem, info.schemaDiff, "required", changedRequiredPropertyName)
+				baseSource, revisionSource := location.SchemaAddedItemSources(operationsSources, info.operationItem, info.schemaDiff, "required", changedRequiredPropertyName)
 				result = append(result, info.newChange(
 					id,
-					[]any{propertyFullName("", changedRequiredPropertyName), info.responseStatus},
+					[]any{schemawalk.PropertyFullName("", changedRequiredPropertyName), info.responseStatus},
 					"",
 				).WithSources(baseSource, revisionSource))
 			}
@@ -56,10 +58,10 @@ func ResponsePropertyBecameRequiredCheck(diffReport *diff.Diff, operationsSource
 					id = ResponseWriteOnlyPropertyBecameRequiredId
 				}
 
-				propBaseSource, propRevisionSource := SchemaAddedItemSources(operationsSources, info.operationItem, p.propertyDiff, "required", changedRequiredPropertyName)
+				propBaseSource, propRevisionSource := location.SchemaAddedItemSources(operationsSources, info.operationItem, p.propertyDiff, "required", changedRequiredPropertyName)
 				result = append(result, p.newChange(
 					id,
-					[]any{propertyFullName(p.propertyPath, propertyFullName(p.propertyName, changedRequiredPropertyName)), info.responseStatus},
+					[]any{schemawalk.PropertyFullName(p.propertyPath, schemawalk.PropertyFullName(p.propertyName, changedRequiredPropertyName)), info.responseStatus},
 					"",
 				).WithSources(propBaseSource, propRevisionSource))
 			}
diff --git a/checker/check_response_property_const_changed.go b/checker/check_response_property_const_changed.go
index 59e152fe..74ce3c0d 100644
--- a/checker/check_response_property_const_changed.go
+++ b/checker/check_response_property_const_changed.go
@@ -1,6 +1,7 @@
 package checker
 
 import (
+	"github.com/oasdiff/oasdiff/checker/location"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -19,7 +20,7 @@ func ResponsePropertyConstChangedCheck(diffReport *diff.Diff, operationsSources
 	walkModifiedResponseSchemas(diffReport, operationsSources, config, func(info mediaTypeInfo) {
 		if info.schemaDiff.ConstDiff != nil {
 			constDiff := info.schemaDiff.ConstDiff
-			baseSource, revisionSource := SchemaFieldSources(operationsSources, info.operationItem, info.schemaDiff, "const")
+			baseSource, revisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, info.schemaDiff, "const")
 
 			if constDiff.From == nil {
 				result = append(result, info.newChange(
@@ -48,7 +49,7 @@ func ResponsePropertyConstChangedCheck(diffReport *diff.Diff, operationsSources
 			}
 
 			constDiff := p.propertyDiff.ConstDiff
-			propBaseSource, propRevisionSource := SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "const")
+			propBaseSource, propRevisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "const")
 
 			if constDiff.From == nil {
 				result = append(result, p.newChange(
diff --git a/checker/check_response_property_contains_updated.go b/checker/check_response_property_contains_updated.go
index 37f90348..513ef2ab 100644
--- a/checker/check_response_property_contains_updated.go
+++ b/checker/check_response_property_contains_updated.go
@@ -1,6 +1,8 @@
 package checker
 
 import (
+	"github.com/oasdiff/oasdiff/checker/location"
+	"github.com/oasdiff/oasdiff/checker/schemawalk"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -24,7 +26,7 @@ func ResponsePropertyContainsUpdatedCheck(diffReport *diff.Diff, operationsSourc
 
 	walkModifiedResponseSchemas(diffReport, operationsSources, config, func(info mediaTypeInfo) {
 		if containsDiff := info.schemaDiff.ContainsDiff; containsDiff != nil {
-			baseSource, revisionSource := SchemaFieldSources(operationsSources, info.operationItem, info.schemaDiff, "contains")
+			baseSource, revisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, info.schemaDiff, "contains")
 			if containsDiff.SchemaAdded {
 				result = append(result, info.newChange(ResponseBodyContainsAddedId, []any{info.responseStatus}, "").
 					WithSources(nil, revisionSource))
@@ -36,7 +38,7 @@ func ResponsePropertyContainsUpdatedCheck(diffReport *diff.Diff, operationsSourc
 		}
 
 		if d := info.schemaDiff.MinContainsDiff; d != nil && d.From != nil && d.To != nil {
-			baseSource, revisionSource := SchemaFieldSources(operationsSources, info.operationItem, info.schemaDiff, "minContains")
+			baseSource, revisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, info.schemaDiff, "minContains")
 			if isIncreasedValue(d) {
 				result = append(result, info.newChange(ResponseBodyMinContainsIncreasedId, []any{d.From, d.To, info.responseStatus}, "").
 					WithSources(baseSource, revisionSource))
@@ -48,7 +50,7 @@ func ResponsePropertyContainsUpdatedCheck(diffReport *diff.Diff, operationsSourc
 		}
 
 		if d := info.schemaDiff.MaxContainsDiff; d != nil && d.From != nil && d.To != nil {
-			baseSource, revisionSource := SchemaFieldSources(operationsSources, info.operationItem, info.schemaDiff, "maxContains")
+			baseSource, revisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, info.schemaDiff, "maxContains")
 			if isIncreasedValue(d) {
 				result = append(result, info.newChange(ResponseBodyMaxContainsIncreasedId, []any{d.From, d.To, info.responseStatus}, "").
 					WithSources(baseSource, revisionSource))
@@ -60,10 +62,10 @@ func ResponsePropertyContainsUpdatedCheck(diffReport *diff.Diff, operationsSourc
 		}
 
 		info.walkProperties(func(p propertyInfo) {
-			propName := propertyFullName(p.propertyPath, p.propertyName)
+			propName := schemawalk.PropertyFullName(p.propertyPath, p.propertyName)
 
 			if containsDiff := p.propertyDiff.ContainsDiff; containsDiff != nil {
-				propBaseSource, propRevisionSource := SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "contains")
+				propBaseSource, propRevisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "contains")
 				if containsDiff.SchemaAdded {
 					result = append(result, p.newChange(ResponsePropertyContainsAddedId, []any{propName, info.responseStatus}, "").
 						WithSources(nil, propRevisionSource))
@@ -75,7 +77,7 @@ func ResponsePropertyContainsUpdatedCheck(diffReport *diff.Diff, operationsSourc
 			}
 
 			if d := p.propertyDiff.MinContainsDiff; d != nil && d.From != nil && d.To != nil {
-				propBaseSource, propRevisionSource := SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "minContains")
+				propBaseSource, propRevisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "minContains")
 				if isIncreasedValue(d) {
 					result = append(result, p.newChange(ResponsePropertyMinContainsIncreasedId, []any{propName, d.From, d.To, info.responseStatus}, "").
 						WithSources(propBaseSource, propRevisionSource))
@@ -87,7 +89,7 @@ func ResponsePropertyContainsUpdatedCheck(diffReport *diff.Diff, operationsSourc
 			}
 
 			if d := p.propertyDiff.MaxContainsDiff; d != nil && d.From != nil && d.To != nil {
-				propBaseSource, propRevisionSource := SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "maxContains")
+				propBaseSource, propRevisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "maxContains")
 				if isIncreasedValue(d) {
 					result = append(result, p.newChange(ResponsePropertyMaxContainsIncreasedId, []any{propName, d.From, d.To, info.responseStatus}, "").
 						WithSources(propBaseSource, propRevisionSource))
diff --git a/checker/check_response_property_content_updated.go b/checker/check_response_property_content_updated.go
index 0be038ae..c145f077 100644
--- a/checker/check_response_property_content_updated.go
+++ b/checker/check_response_property_content_updated.go
@@ -1,6 +1,8 @@
 package checker
 
 import (
+	"github.com/oasdiff/oasdiff/checker/location"
+	"github.com/oasdiff/oasdiff/checker/schemawalk"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -21,7 +23,7 @@ func ResponsePropertyContentUpdatedCheck(diffReport *diff.Diff, operationsSource
 
 	walkModifiedResponseSchemas(diffReport, operationsSources, config, func(info mediaTypeInfo) {
 		if info.schemaDiff.ContentSchemaDiff != nil {
-			baseSource, revisionSource := SchemaFieldSources(operationsSources, info.operationItem, info.schemaDiff, "contentSchema")
+			baseSource, revisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, info.schemaDiff, "contentSchema")
 			if info.schemaDiff.ContentSchemaDiff.SchemaAdded {
 				result = append(result, info.newChange(ResponseBodyContentSchemaAddedId, []any{info.responseStatus}, "").
 					WithSources(nil, revisionSource))
@@ -33,24 +35,24 @@ func ResponsePropertyContentUpdatedCheck(diffReport *diff.Diff, operationsSource
 		}
 
 		if info.schemaDiff.ContentMediaTypeDiff != nil {
-			baseSource, revisionSource := SchemaFieldSources(operationsSources, info.operationItem, info.schemaDiff, "contentMediaType")
+			baseSource, revisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, info.schemaDiff, "contentMediaType")
 			d := info.schemaDiff.ContentMediaTypeDiff
 			result = append(result, info.newChange(ResponseBodyContentMediaTypeChangedId, []any{d.From, d.To, info.responseStatus}, "").
 				WithSources(baseSource, revisionSource))
 		}
 
 		if info.schemaDiff.ContentEncodingDiff != nil {
-			baseSource, revisionSource := SchemaFieldSources(operationsSources, info.operationItem, info.schemaDiff, "contentEncoding")
+			baseSource, revisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, info.schemaDiff, "contentEncoding")
 			d := info.schemaDiff.ContentEncodingDiff
 			result = append(result, info.newChange(ResponseBodyContentEncodingChangedId, []any{d.From, d.To, info.responseStatus}, "").
 				WithSources(baseSource, revisionSource))
 		}
 
 		info.walkProperties(func(p propertyInfo) {
-			propName := propertyFullName(p.propertyPath, p.propertyName)
+			propName := schemawalk.PropertyFullName(p.propertyPath, p.propertyName)
 
 			if p.propertyDiff.ContentSchemaDiff != nil {
-				propBaseSource, propRevisionSource := SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "contentSchema")
+				propBaseSource, propRevisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "contentSchema")
 				if p.propertyDiff.ContentSchemaDiff.SchemaAdded {
 					result = append(result, p.newChange(ResponsePropertyContentSchemaAddedId, []any{propName, info.responseStatus}, "").
 						WithSources(nil, propRevisionSource))
@@ -62,14 +64,14 @@ func ResponsePropertyContentUpdatedCheck(diffReport *diff.Diff, operationsSource
 			}
 
 			if p.propertyDiff.ContentMediaTypeDiff != nil {
-				propBaseSource, propRevisionSource := SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "contentMediaType")
+				propBaseSource, propRevisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "contentMediaType")
 				d := p.propertyDiff.ContentMediaTypeDiff
 				result = append(result, p.newChange(ResponsePropertyContentMediaTypeChangedId, []any{propName, d.From, d.To, info.responseStatus}, "").
 					WithSources(propBaseSource, propRevisionSource))
 			}
 
 			if p.propertyDiff.ContentEncodingDiff != nil {
-				propBaseSource, propRevisionSource := SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "contentEncoding")
+				propBaseSource, propRevisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "contentEncoding")
 				d := p.propertyDiff.ContentEncodingDiff
 				result = append(result, p.newChange(ResponsePropertyContentEncodingChangedId, []any{propName, d.From, d.To, info.responseStatus}, "").
 					WithSources(propBaseSource, propRevisionSource))
diff --git a/checker/check_response_property_default_value_changed.go b/checker/check_response_property_default_value_changed.go
index 2d533f97..5d75a44a 100644
--- a/checker/check_response_property_default_value_changed.go
+++ b/checker/check_response_property_default_value_changed.go
@@ -1,6 +1,7 @@
 package checker
 
 import (
+	"github.com/oasdiff/oasdiff/checker/location"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -19,7 +20,7 @@ func ResponsePropertyDefaultValueChangedCheck(diffReport *diff.Diff, operationsS
 	walkModifiedResponseSchemas(diffReport, operationsSources, config, func(info mediaTypeInfo) {
 		if info.schemaDiff.DefaultDiff != nil {
 			defaultValueDiff := info.schemaDiff.DefaultDiff
-			baseSource, revisionSource := SchemaFieldSources(operationsSources, info.operationItem, info.schemaDiff, "default")
+			baseSource, revisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, info.schemaDiff, "default")
 			append1 := func(messageId string, a ...any) {
 				result = append(result, info.newChange(messageId, a, "").WithSources(baseSource, revisionSource))
 			}
@@ -38,7 +39,7 @@ func ResponsePropertyDefaultValueChangedCheck(diffReport *diff.Diff, operationsS
 			}
 
 			defaultValueDiff := p.propertyDiff.DefaultDiff
-			propBaseSource, propRevisionSource := SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "default")
+			propBaseSource, propRevisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "default")
 			appendProp := func(messageId string, a ...any) {
 				result = append(result, p.newChange(messageId, a, "").WithSources(propBaseSource, propRevisionSource))
 			}
diff --git a/checker/check_response_property_dependent_required_changed.go b/checker/check_response_property_dependent_required_changed.go
index f3682ca9..8fa5fe03 100644
--- a/checker/check_response_property_dependent_required_changed.go
+++ b/checker/check_response_property_dependent_required_changed.go
@@ -3,6 +3,8 @@ package checker
 import (
 	"strings"
 
+	"github.com/oasdiff/oasdiff/checker/location"
+	"github.com/oasdiff/oasdiff/checker/schemawalk"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -21,7 +23,7 @@ func ResponsePropertyDependentRequiredChangedCheck(diffReport *diff.Diff, operat
 	walkModifiedResponseSchemas(diffReport, operationsSources, config, func(info mediaTypeInfo) {
 		if info.schemaDiff.DependentRequiredDiff != nil {
 			depReqDiff := info.schemaDiff.DependentRequiredDiff
-			baseSource, revisionSource := SchemaFieldSources(operationsSources, info.operationItem, info.schemaDiff, "dependentRequired")
+			baseSource, revisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, info.schemaDiff, "dependentRequired")
 			for key, values := range depReqDiff.Added {
 				result = append(result, info.newChange(
 					ResponseBodyDependentRequiredAddedId,
@@ -50,8 +52,8 @@ func ResponsePropertyDependentRequiredChangedCheck(diffReport *diff.Diff, operat
 				return
 			}
 			depReqDiff := p.propertyDiff.DependentRequiredDiff
-			propName := propertyFullName(p.propertyPath, p.propertyName)
-			propBaseSource, propRevisionSource := SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "dependentRequired")
+			propName := schemawalk.PropertyFullName(p.propertyPath, p.propertyName)
+			propBaseSource, propRevisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "dependentRequired")
 			for key, values := range depReqDiff.Added {
 				result = append(result, p.newChange(
 					ResponsePropertyDependentRequiredAddedId,
diff --git a/checker/check_response_property_dependent_schemas_updated.go b/checker/check_response_property_dependent_schemas_updated.go
index 4c381cac..da80ffec 100644
--- a/checker/check_response_property_dependent_schemas_updated.go
+++ b/checker/check_response_property_dependent_schemas_updated.go
@@ -1,6 +1,8 @@
 package checker
 
 import (
+	"github.com/oasdiff/oasdiff/checker/location"
+	"github.com/oasdiff/oasdiff/checker/schemawalk"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -18,12 +20,12 @@ func ResponsePropertyDependentSchemasUpdatedCheck(diffReport *diff.Diff, operati
 		if info.schemaDiff.DependentSchemasDiff != nil {
 			depSchemasDiff := info.schemaDiff.DependentSchemasDiff
 			for _, name := range depSchemasDiff.Added {
-				revisionSource := schemaMapItemSource(operationsSources, info.operationItem.Revision, depSchemasDiff.Revision, name)
+				revisionSource := location.SchemaMapItemSource(operationsSources, info.operationItem.Revision, depSchemasDiff.Revision, name)
 				result = append(result, info.newChange(ResponseBodyDependentSchemaAddedId, []any{name, info.responseStatus}, "").
 					WithSources(nil, revisionSource))
 			}
 			for _, name := range depSchemasDiff.Deleted {
-				baseSource := schemaMapItemSource(operationsSources, info.operationItem.Base, depSchemasDiff.Base, name)
+				baseSource := location.SchemaMapItemSource(operationsSources, info.operationItem.Base, depSchemasDiff.Base, name)
 				result = append(result, info.newChange(ResponseBodyDependentSchemaRemovedId, []any{name, info.responseStatus}, "").
 					WithSources(baseSource, nil))
 			}
@@ -33,15 +35,15 @@ func ResponsePropertyDependentSchemasUpdatedCheck(diffReport *diff.Diff, operati
 			if p.propertyDiff.DependentSchemasDiff == nil {
 				return
 			}
-			propName := propertyFullName(p.propertyPath, p.propertyName)
+			propName := schemawalk.PropertyFullName(p.propertyPath, p.propertyName)
 			depSchemasDiff := p.propertyDiff.DependentSchemasDiff
 			for _, name := range depSchemasDiff.Added {
-				revisionSource := schemaMapItemSource(operationsSources, info.operationItem.Revision, depSchemasDiff.Revision, name)
+				revisionSource := location.SchemaMapItemSource(operationsSources, info.operationItem.Revision, depSchemasDiff.Revision, name)
 				result = append(result, p.newChange(ResponsePropertyDependentSchemaAddedId, []any{name, propName, info.responseStatus}, "").
 					WithSources(nil, revisionSource))
 			}
 			for _, name := range depSchemasDiff.Deleted {
-				baseSource := schemaMapItemSource(operationsSources, info.operationItem.Base, depSchemasDiff.Base, name)
+				baseSource := location.SchemaMapItemSource(operationsSources, info.operationItem.Base, depSchemasDiff.Base, name)
 				result = append(result, p.newChange(ResponsePropertyDependentSchemaRemovedId, []any{name, propName, info.responseStatus}, "").
 					WithSources(baseSource, nil))
 			}
diff --git a/checker/check_response_property_deprecation.go b/checker/check_response_property_deprecation.go
index d54696ef..d9ee88a2 100644
--- a/checker/check_response_property_deprecation.go
+++ b/checker/check_response_property_deprecation.go
@@ -4,6 +4,8 @@ import (
 	"time"
 
 	"cloud.google.com/go/civil"
+	"github.com/oasdiff/oasdiff/checker/location"
+	"github.com/oasdiff/oasdiff/checker/schemawalk"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -37,8 +39,8 @@ func ResponsePropertyDeprecationCheck(diffReport *diff.Diff, operationsSources *
 				return
 			}
 
-			propName := propertyFullName(p.propertyPath, p.propertyName)
-			propBaseSource, propRevisionSource := SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "deprecated")
+			propName := schemawalk.PropertyFullName(p.propertyPath, p.propertyName)
+			propBaseSource, propRevisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "deprecated")
 
 			// Check if property was reactivated (un-deprecated)
 			if p.propertyDiff.DeprecatedDiff.To == nil || p.propertyDiff.DeprecatedDiff.To == false {
diff --git a/checker/check_response_property_enum_value_added.go b/checker/check_response_property_enum_value_added.go
index a3eba4a1..d723650e 100644
--- a/checker/check_response_property_enum_value_added.go
+++ b/checker/check_response_property_enum_value_added.go
@@ -3,6 +3,8 @@ package checker
 import (
 	"fmt"
 
+	"github.com/oasdiff/oasdiff/checker/location"
+	"github.com/oasdiff/oasdiff/checker/schemawalk"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -31,10 +33,10 @@ func ResponsePropertyEnumValueAddedCheck(diffReport *diff.Diff, operationsSource
 			}
 
 			for _, enumVal := range enumDiff.Added {
-				baseSource, revisionSource := SchemaAddedItemSources(operationsSources, info.operationItem, p.propertyDiff, "enum", fmt.Sprintf("%v", enumVal))
+				baseSource, revisionSource := location.SchemaAddedItemSources(operationsSources, info.operationItem, p.propertyDiff, "enum", fmt.Sprintf("%v", enumVal))
 				result = append(result, p.newChange(
 					id,
-					[]any{enumVal, propertyFullName(p.propertyPath, p.propertyName), info.responseStatus},
+					[]any{enumVal, schemawalk.PropertyFullName(p.propertyPath, p.propertyName), info.responseStatus},
 					comment,
 				).WithSources(baseSource, revisionSource))
 			}
diff --git a/checker/check_response_property_enum_value_removed.go b/checker/check_response_property_enum_value_removed.go
index b28dd5ca..4c13cc72 100644
--- a/checker/check_response_property_enum_value_removed.go
+++ b/checker/check_response_property_enum_value_removed.go
@@ -3,6 +3,8 @@ package checker
 import (
 	"fmt"
 
+	"github.com/oasdiff/oasdiff/checker/location"
+	"github.com/oasdiff/oasdiff/checker/schemawalk"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -21,10 +23,10 @@ func ResponseParameterEnumValueRemovedCheck(diffReport *diff.Diff, operationsSou
 			}
 
 			for _, enumVal := range enumDiff.Deleted {
-				baseSource, revisionSource := SchemaDeletedItemSources(operationsSources, info.operationItem, p.propertyDiff, "enum", fmt.Sprintf("%v", enumVal))
+				baseSource, revisionSource := location.SchemaDeletedItemSources(operationsSources, info.operationItem, p.propertyDiff, "enum", fmt.Sprintf("%v", enumVal))
 				result = append(result, p.newChange(
 					ResponsePropertyEnumValueRemovedId,
-					[]any{enumVal, propertyFullName(p.propertyPath, p.propertyName), info.responseStatus},
+					[]any{enumVal, schemawalk.PropertyFullName(p.propertyPath, p.propertyName), info.responseStatus},
 					"",
 				).WithSources(baseSource, revisionSource))
 			}
diff --git a/checker/check_response_property_if_updated.go b/checker/check_response_property_if_updated.go
index e3178036..8c4afaf5 100644
--- a/checker/check_response_property_if_updated.go
+++ b/checker/check_response_property_if_updated.go
@@ -1,6 +1,8 @@
 package checker
 
 import (
+	"github.com/oasdiff/oasdiff/checker/location"
+	"github.com/oasdiff/oasdiff/checker/schemawalk"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -37,7 +39,7 @@ func ResponsePropertyIfUpdatedCheck(diffReport *diff.Diff, operationsSources *di
 			if entry.schemaDiff == nil {
 				continue
 			}
-			baseSource, revisionSource := SchemaFieldSources(operationsSources, info.operationItem, info.schemaDiff, entry.field)
+			baseSource, revisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, info.schemaDiff, entry.field)
 			if entry.schemaDiff.SchemaAdded {
 				result = append(result, info.newChange(entry.addedId, []any{info.responseStatus}, "").
 					WithSources(nil, revisionSource))
@@ -49,7 +51,7 @@ func ResponsePropertyIfUpdatedCheck(diffReport *diff.Diff, operationsSources *di
 		}
 
 		info.walkProperties(func(p propertyInfo) {
-			propName := propertyFullName(p.propertyPath, p.propertyName)
+			propName := schemawalk.PropertyFullName(p.propertyPath, p.propertyName)
 
 			for _, entry := range []struct {
 				schemaDiff *diff.SchemaDiff
@@ -64,7 +66,7 @@ func ResponsePropertyIfUpdatedCheck(diffReport *diff.Diff, operationsSources *di
 				if entry.schemaDiff == nil {
 					continue
 				}
-				propBaseSource, propRevisionSource := SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, entry.field)
+				propBaseSource, propRevisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, entry.field)
 				if entry.schemaDiff.SchemaAdded {
 					result = append(result, p.newChange(entry.addedId, []any{propName, info.responseStatus}, "").
 						WithSources(nil, propRevisionSource))
diff --git a/checker/check_response_property_list_of_types_changed.go b/checker/check_response_property_list_of_types_changed.go
index 1cdd6efd..a339bcbc 100644
--- a/checker/check_response_property_list_of_types_changed.go
+++ b/checker/check_response_property_list_of_types_changed.go
@@ -33,6 +33,7 @@ func ResponsePropertyListOfTypesChangedCheck(diffReport *diff.Diff, operationsSo
 			}
 			result = append(result, checkPropertyListOfTypesChange(
 				opInfo,
+				p.schemaDiff,
 				p.propertyPath,
 				p.propertyName,
 				p.propertyDiff,
diff --git a/checker/check_response_property_max_increased.go b/checker/check_response_property_max_increased.go
index 220be705..32670987 100644
--- a/checker/check_response_property_max_increased.go
+++ b/checker/check_response_property_max_increased.go
@@ -1,6 +1,8 @@
 package checker
 
 import (
+	"github.com/oasdiff/oasdiff/checker/location"
+	"github.com/oasdiff/oasdiff/checker/schemawalk"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -17,7 +19,7 @@ func ResponsePropertyMaxIncreasedCheck(diffReport *diff.Diff, operationsSources
 	walkModifiedResponseSchemas(diffReport, operationsSources, config, func(info mediaTypeInfo) {
 		if maxDiff := info.schemaDiff.MaxDiff; maxDiff != nil &&
 			maxDiff.From != nil && maxDiff.To != nil && isIncreasedValue(maxDiff) {
-			baseSource, revisionSource := SchemaFieldSources(operationsSources, info.operationItem, info.schemaDiff, "maximum")
+			baseSource, revisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, info.schemaDiff, "maximum")
 			result = append(result, info.newChange(
 				ResponseBodyMaxIncreasedId,
 				[]any{maxDiff.From, maxDiff.To},
@@ -26,7 +28,7 @@ func ResponsePropertyMaxIncreasedCheck(diffReport *diff.Diff, operationsSources
 		}
 		if exMaxDiff := info.schemaDiff.ExclusiveMaxDiff; exMaxDiff != nil &&
 			exMaxDiff.From != nil && exMaxDiff.To != nil && isIncreasedValue(exMaxDiff) {
-			exBaseSource, exRevisionSource := SchemaFieldSources(operationsSources, info.operationItem, info.schemaDiff, "exclusiveMaximum")
+			exBaseSource, exRevisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, info.schemaDiff, "exclusiveMaximum")
 			result = append(result, info.newChange(
 				ResponseBodyExclusiveMaxIncreasedId,
 				[]any{exMaxDiff.From, exMaxDiff.To},
@@ -35,11 +37,11 @@ func ResponsePropertyMaxIncreasedCheck(diffReport *diff.Diff, operationsSources
 		}
 
 		info.walkProperties(func(p propertyInfo) {
-			propName := propertyFullName(p.propertyPath, p.propertyName)
+			propName := schemawalk.PropertyFullName(p.propertyPath, p.propertyName)
 
 			if maxDiff := p.propertyDiff.MaxDiff; maxDiff != nil &&
 				maxDiff.To != nil && maxDiff.From != nil && isIncreasedValue(maxDiff) {
-				propBaseSource, propRevisionSource := SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "maximum")
+				propBaseSource, propRevisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "maximum")
 				result = append(result, p.newChange(
 					ResponsePropertyMaxIncreasedId,
 					[]any{propName, maxDiff.From, maxDiff.To, info.responseStatus},
@@ -49,7 +51,7 @@ func ResponsePropertyMaxIncreasedCheck(diffReport *diff.Diff, operationsSources
 
 			if exMaxDiff := p.propertyDiff.ExclusiveMaxDiff; exMaxDiff != nil &&
 				exMaxDiff.To != nil && exMaxDiff.From != nil && isIncreasedValue(exMaxDiff) {
-				propBaseSource, propRevisionSource := SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "exclusiveMaximum")
+				propBaseSource, propRevisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "exclusiveMaximum")
 				result = append(result, p.newChange(
 					ResponsePropertyExclusiveMaxIncreasedId,
 					[]any{propName, exMaxDiff.From, exMaxDiff.To, info.responseStatus},
diff --git a/checker/check_response_property_max_items_increased.go b/checker/check_response_property_max_items_increased.go
index 85f20093..bf0ccdd3 100644
--- a/checker/check_response_property_max_items_increased.go
+++ b/checker/check_response_property_max_items_increased.go
@@ -1,6 +1,8 @@
 package checker
 
 import (
+	"github.com/oasdiff/oasdiff/checker/location"
+	"github.com/oasdiff/oasdiff/checker/schemawalk"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -17,7 +19,7 @@ func ResponsePropertyMaxItemsIncreasedCheck(diffReport *diff.Diff, operationsSou
 			maxItemsDiff.From != nil &&
 			maxItemsDiff.To != nil &&
 			isIncreasedValue(maxItemsDiff) {
-			baseSource, revisionSource := SchemaFieldSources(operationsSources, info.operationItem, info.schemaDiff, "maxItems")
+			baseSource, revisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, info.schemaDiff, "maxItems")
 			result = append(result, info.newChange(
 				ResponseBodyMaxItemsIncreasedId,
 				[]any{maxItemsDiff.From, maxItemsDiff.To},
@@ -38,10 +40,10 @@ func ResponsePropertyMaxItemsIncreasedCheck(diffReport *diff.Diff, operationsSou
 				return
 			}
 
-			propBaseSource, propRevisionSource := SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "maxItems")
+			propBaseSource, propRevisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "maxItems")
 			result = append(result, p.newChange(
 				ResponsePropertyMaxItemsIncreasedId,
-				[]any{propertyFullName(p.propertyPath, p.propertyName), maxItemsDiff.From, maxItemsDiff.To, info.responseStatus},
+				[]any{schemawalk.PropertyFullName(p.propertyPath, p.propertyName), maxItemsDiff.From, maxItemsDiff.To, info.responseStatus},
 				"",
 			).WithSources(propBaseSource, propRevisionSource))
 		})
diff --git a/checker/check_response_property_max_length_increased.go b/checker/check_response_property_max_length_increased.go
index 77f48a87..cf296553 100644
--- a/checker/check_response_property_max_length_increased.go
+++ b/checker/check_response_property_max_length_increased.go
@@ -1,6 +1,8 @@
 package checker
 
 import (
+	"github.com/oasdiff/oasdiff/checker/location"
+	"github.com/oasdiff/oasdiff/checker/schemawalk"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -17,7 +19,7 @@ func ResponsePropertyMaxLengthIncreasedCheck(diffReport *diff.Diff, operationsSo
 			maxLengthDiff.From != nil &&
 			maxLengthDiff.To != nil &&
 			isIncreasedValue(maxLengthDiff) {
-			baseSource, revisionSource := SchemaFieldSources(operationsSources, info.operationItem, info.schemaDiff, "maxLength")
+			baseSource, revisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, info.schemaDiff, "maxLength")
 			result = append(result, info.newChange(
 				ResponseBodyMaxLengthIncreasedId,
 				[]any{maxLengthDiff.From, maxLengthDiff.To},
@@ -38,10 +40,10 @@ func ResponsePropertyMaxLengthIncreasedCheck(diffReport *diff.Diff, operationsSo
 				return
 			}
 
-			propBaseSource, propRevisionSource := SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "maxLength")
+			propBaseSource, propRevisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "maxLength")
 			result = append(result, p.newChange(
 				ResponsePropertyMaxLengthIncreasedId,
-				[]any{propertyFullName(p.propertyPath, p.propertyName), maxLengthDiff.From, maxLengthDiff.To, info.responseStatus},
+				[]any{schemawalk.PropertyFullName(p.propertyPath, p.propertyName), maxLengthDiff.From, maxLengthDiff.To, info.responseStatus},
 				"",
 			).WithSources(propBaseSource, propRevisionSource))
 		})
diff --git a/checker/check_response_property_max_length_unset.go b/checker/check_response_property_max_length_unset.go
index f2a37592..aa5d65bf 100644
--- a/checker/check_response_property_max_length_unset.go
+++ b/checker/check_response_property_max_length_unset.go
@@ -1,6 +1,8 @@
 package checker
 
 import (
+	"github.com/oasdiff/oasdiff/checker/location"
+	"github.com/oasdiff/oasdiff/checker/schemawalk"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -15,7 +17,7 @@ func ResponsePropertyMaxLengthUnsetCheck(diffReport *diff.Diff, operationsSource
 	walkModifiedResponseSchemas(diffReport, operationsSources, config, func(info mediaTypeInfo) {
 		if maxLengthDiff := info.schemaDiff.MaxLengthDiff; maxLengthDiff != nil &&
 			maxLengthDiff.From != nil && maxLengthDiff.To == nil {
-			baseSource, _ := SchemaFieldSources(operationsSources, info.operationItem, info.schemaDiff, "maxLength")
+			baseSource, _ := location.SchemaFieldSources(operationsSources, info.operationItem, info.schemaDiff, "maxLength")
 			result = append(result, info.newChange(
 				ResponseBodyMaxLengthUnsetId,
 				[]any{maxLengthDiff.From},
@@ -29,10 +31,10 @@ func ResponsePropertyMaxLengthUnsetCheck(diffReport *diff.Diff, operationsSource
 				return
 			}
 
-			propBaseSource, _ := SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "maxLength")
+			propBaseSource, _ := location.SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "maxLength")
 			result = append(result, p.newChange(
 				ResponsePropertyMaxLengthUnsetId,
-				[]any{propertyFullName(p.propertyPath, p.propertyName), maxLengthDiff.From, info.responseStatus},
+				[]any{schemawalk.PropertyFullName(p.propertyPath, p.propertyName), maxLengthDiff.From, info.responseStatus},
 				"",
 			).WithSources(propBaseSource, nil))
 		})
diff --git a/checker/check_response_property_max_properties_increased.go b/checker/check_response_property_max_properties_increased.go
index 4330f6cd..35feb4fb 100644
--- a/checker/check_response_property_max_properties_increased.go
+++ b/checker/check_response_property_max_properties_increased.go
@@ -1,6 +1,8 @@
 package checker
 
 import (
+	"github.com/oasdiff/oasdiff/checker/location"
+	"github.com/oasdiff/oasdiff/checker/schemawalk"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -17,7 +19,7 @@ func ResponsePropertyMaxPropertiesIncreasedCheck(diffReport *diff.Diff, operatio
 			maxPropertiesDiff.From != nil &&
 			maxPropertiesDiff.To != nil &&
 			isIncreasedValue(maxPropertiesDiff) {
-			baseSource, revisionSource := SchemaFieldSources(operationsSources, info.operationItem, info.schemaDiff, "maxProperties")
+			baseSource, revisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, info.schemaDiff, "maxProperties")
 			result = append(result, info.newChange(
 				ResponseBodyMaxPropertiesIncreasedId,
 				[]any{maxPropertiesDiff.From, maxPropertiesDiff.To},
@@ -38,10 +40,10 @@ func ResponsePropertyMaxPropertiesIncreasedCheck(diffReport *diff.Diff, operatio
 				return
 			}
 
-			propBaseSource, propRevisionSource := SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "maxProperties")
+			propBaseSource, propRevisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "maxProperties")
 			result = append(result, p.newChange(
 				ResponsePropertyMaxPropertiesIncreasedId,
-				[]any{propertyFullName(p.propertyPath, p.propertyName), maxPropertiesDiff.From, maxPropertiesDiff.To, info.responseStatus},
+				[]any{schemawalk.PropertyFullName(p.propertyPath, p.propertyName), maxPropertiesDiff.From, maxPropertiesDiff.To, info.responseStatus},
 				"",
 			).WithSources(propBaseSource, propRevisionSource))
 		})
diff --git a/checker/check_response_property_min_decreased.go b/checker/check_response_property_min_decreased.go
index 177287d8..c897e8c5 100644
--- a/checker/check_response_property_min_decreased.go
+++ b/checker/check_response_property_min_decreased.go
@@ -1,6 +1,8 @@
 package checker
 
 import (
+	"github.com/oasdiff/oasdiff/checker/location"
+	"github.com/oasdiff/oasdiff/checker/schemawalk"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -17,7 +19,7 @@ func ResponsePropertyMinDecreasedCheck(diffReport *diff.Diff, operationsSources
 	walkModifiedResponseSchemas(diffReport, operationsSources, config, func(info mediaTypeInfo) {
 		if minDiff := info.schemaDiff.MinDiff; minDiff != nil &&
 			minDiff.From != nil && minDiff.To != nil && isDecreasedValue(minDiff) {
-			baseSource, revisionSource := SchemaFieldSources(operationsSources, info.operationItem, info.schemaDiff, "minimum")
+			baseSource, revisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, info.schemaDiff, "minimum")
 			result = append(result, info.newChange(
 				ResponseBodyMinDecreasedId,
 				[]any{minDiff.From, minDiff.To},
@@ -26,7 +28,7 @@ func ResponsePropertyMinDecreasedCheck(diffReport *diff.Diff, operationsSources
 		}
 		if exMinDiff := info.schemaDiff.ExclusiveMinDiff; exMinDiff != nil &&
 			exMinDiff.From != nil && exMinDiff.To != nil && isDecreasedValue(exMinDiff) {
-			exBaseSource, exRevisionSource := SchemaFieldSources(operationsSources, info.operationItem, info.schemaDiff, "exclusiveMinimum")
+			exBaseSource, exRevisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, info.schemaDiff, "exclusiveMinimum")
 			result = append(result, info.newChange(
 				ResponseBodyExclusiveMinDecreasedId,
 				[]any{exMinDiff.From, exMinDiff.To},
@@ -35,11 +37,11 @@ func ResponsePropertyMinDecreasedCheck(diffReport *diff.Diff, operationsSources
 		}
 
 		info.walkProperties(func(p propertyInfo) {
-			propName := propertyFullName(p.propertyPath, p.propertyName)
+			propName := schemawalk.PropertyFullName(p.propertyPath, p.propertyName)
 
 			if minDiff := p.propertyDiff.MinDiff; minDiff != nil &&
 				minDiff.To != nil && minDiff.From != nil && isDecreasedValue(minDiff) {
-				propBaseSource, propRevisionSource := SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "minimum")
+				propBaseSource, propRevisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "minimum")
 				result = append(result, p.newChange(
 					ResponsePropertyMinDecreasedId,
 					[]any{propName, minDiff.From, minDiff.To, info.responseStatus},
@@ -49,7 +51,7 @@ func ResponsePropertyMinDecreasedCheck(diffReport *diff.Diff, operationsSources
 
 			if exMinDiff := p.propertyDiff.ExclusiveMinDiff; exMinDiff != nil &&
 				exMinDiff.To != nil && exMinDiff.From != nil && isDecreasedValue(exMinDiff) {
-				propBaseSource, propRevisionSource := SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "exclusiveMinimum")
+				propBaseSource, propRevisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "exclusiveMinimum")
 				result = append(result, p.newChange(
 					ResponsePropertyExclusiveMinDecreasedId,
 					[]any{propName, exMinDiff.From, exMinDiff.To, info.responseStatus},
diff --git a/checker/check_response_property_min_items_decreased.go b/checker/check_response_property_min_items_decreased.go
index 1a2022c4..ae77b4e7 100644
--- a/checker/check_response_property_min_items_decreased.go
+++ b/checker/check_response_property_min_items_decreased.go
@@ -1,6 +1,8 @@
 package checker
 
 import (
+	"github.com/oasdiff/oasdiff/checker/location"
+	"github.com/oasdiff/oasdiff/checker/schemawalk"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -15,7 +17,7 @@ func ResponsePropertyMinItemsDecreasedCheck(diffReport *diff.Diff, operationsSou
 	walkModifiedResponseSchemas(diffReport, operationsSources, config, func(info mediaTypeInfo) {
 		if minItemsDiff := info.schemaDiff.MinItemsDiff; minItemsDiff != nil &&
 			!uintBoundUnset(minItemsDiff) && isDecreasedValue(minItemsDiff) {
-			baseSource, revisionSource := SchemaFieldSources(operationsSources, info.operationItem, info.schemaDiff, "minItems")
+			baseSource, revisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, info.schemaDiff, "minItems")
 			result = append(result, info.newChange(
 				ResponseBodyMinItemsDecreasedId,
 				[]any{minItemsDiff.From, minItemsDiff.To},
@@ -32,10 +34,10 @@ func ResponsePropertyMinItemsDecreasedCheck(diffReport *diff.Diff, operationsSou
 				return
 			}
 
-			propBaseSource, propRevisionSource := SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "minItems")
+			propBaseSource, propRevisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "minItems")
 			result = append(result, p.newChange(
 				ResponsePropertyMinItemsDecreasedId,
-				[]any{propertyFullName(p.propertyPath, p.propertyName), minItemsDiff.From, minItemsDiff.To, info.responseStatus},
+				[]any{schemawalk.PropertyFullName(p.propertyPath, p.propertyName), minItemsDiff.From, minItemsDiff.To, info.responseStatus},
 				"",
 			).WithSources(propBaseSource, propRevisionSource))
 		})
diff --git a/checker/check_response_property_min_items_unset.go b/checker/check_response_property_min_items_unset.go
index 38c17272..9e98a203 100644
--- a/checker/check_response_property_min_items_unset.go
+++ b/checker/check_response_property_min_items_unset.go
@@ -1,6 +1,8 @@
 package checker
 
 import (
+	"github.com/oasdiff/oasdiff/checker/location"
+	"github.com/oasdiff/oasdiff/checker/schemawalk"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -14,7 +16,7 @@ func ResponsePropertyMinItemsUnsetCheck(diffReport *diff.Diff, operationsSources
 
 	walkModifiedResponseSchemas(diffReport, operationsSources, config, func(info mediaTypeInfo) {
 		if minItemsDiff := info.schemaDiff.MinItemsDiff; uintBoundUnset(minItemsDiff) {
-			baseSource, _ := SchemaFieldSources(operationsSources, info.operationItem, info.schemaDiff, "minItems")
+			baseSource, _ := location.SchemaFieldSources(operationsSources, info.operationItem, info.schemaDiff, "minItems")
 			result = append(result, info.newChange(
 				ResponseBodyMinItemsUnsetId,
 				[]any{minItemsDiff.From},
@@ -28,10 +30,10 @@ func ResponsePropertyMinItemsUnsetCheck(diffReport *diff.Diff, operationsSources
 				return
 			}
 
-			propBaseSource, _ := SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "minItems")
+			propBaseSource, _ := location.SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "minItems")
 			result = append(result, p.newChange(
 				ResponsePropertyMinItemsUnsetId,
-				[]any{propertyFullName(p.propertyPath, p.propertyName), minItemsDiff.From, info.responseStatus},
+				[]any{schemawalk.PropertyFullName(p.propertyPath, p.propertyName), minItemsDiff.From, info.responseStatus},
 				"",
 			).WithSources(propBaseSource, nil))
 		})
diff --git a/checker/check_response_property_min_length_decreased.go b/checker/check_response_property_min_length_decreased.go
index f285809c..20d510f7 100644
--- a/checker/check_response_property_min_length_decreased.go
+++ b/checker/check_response_property_min_length_decreased.go
@@ -1,6 +1,8 @@
 package checker
 
 import (
+	"github.com/oasdiff/oasdiff/checker/location"
+	"github.com/oasdiff/oasdiff/checker/schemawalk"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -15,7 +17,7 @@ func ResponsePropertyMinLengthDecreasedCheck(diffReport *diff.Diff, operationsSo
 	walkModifiedResponseSchemas(diffReport, operationsSources, config, func(info mediaTypeInfo) {
 		if minLengthDiff := info.schemaDiff.MinLengthDiff; minLengthDiff != nil &&
 			!uintBoundUnset(minLengthDiff) && isDecreasedValue(minLengthDiff) {
-			baseSource, revisionSource := SchemaFieldSources(operationsSources, info.operationItem, info.schemaDiff, "minLength")
+			baseSource, revisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, info.schemaDiff, "minLength")
 			result = append(result, info.newChange(
 				ResponseBodyMinLengthDecreasedId,
 				[]any{minLengthDiff.From, minLengthDiff.To},
@@ -32,10 +34,10 @@ func ResponsePropertyMinLengthDecreasedCheck(diffReport *diff.Diff, operationsSo
 				return
 			}
 
-			propBaseSource, propRevisionSource := SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "minLength")
+			propBaseSource, propRevisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "minLength")
 			result = append(result, p.newChange(
 				ResponsePropertyMinLengthDecreasedId,
-				[]any{propertyFullName(p.propertyPath, p.propertyName), minLengthDiff.From, minLengthDiff.To, info.responseStatus},
+				[]any{schemawalk.PropertyFullName(p.propertyPath, p.propertyName), minLengthDiff.From, minLengthDiff.To, info.responseStatus},
 				"",
 			).WithSources(propBaseSource, propRevisionSource))
 		})
diff --git a/checker/check_response_property_min_properties_decreased.go b/checker/check_response_property_min_properties_decreased.go
index 74d4673e..691a02e8 100644
--- a/checker/check_response_property_min_properties_decreased.go
+++ b/checker/check_response_property_min_properties_decreased.go
@@ -1,6 +1,8 @@
 package checker
 
 import (
+	"github.com/oasdiff/oasdiff/checker/location"
+	"github.com/oasdiff/oasdiff/checker/schemawalk"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -15,7 +17,7 @@ func ResponsePropertyMinPropertiesDecreasedCheck(diffReport *diff.Diff, operatio
 	walkModifiedResponseSchemas(diffReport, operationsSources, config, func(info mediaTypeInfo) {
 		if minPropertiesDiff := info.schemaDiff.MinPropsDiff; minPropertiesDiff != nil &&
 			!uintBoundUnset(minPropertiesDiff) && isDecreasedValue(minPropertiesDiff) {
-			baseSource, revisionSource := SchemaFieldSources(operationsSources, info.operationItem, info.schemaDiff, "minProperties")
+			baseSource, revisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, info.schemaDiff, "minProperties")
 			result = append(result, info.newChange(
 				ResponseBodyMinPropertiesDecreasedId,
 				[]any{minPropertiesDiff.From, minPropertiesDiff.To},
@@ -32,10 +34,10 @@ func ResponsePropertyMinPropertiesDecreasedCheck(diffReport *diff.Diff, operatio
 				return
 			}
 
-			propBaseSource, propRevisionSource := SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "minProperties")
+			propBaseSource, propRevisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "minProperties")
 			result = append(result, p.newChange(
 				ResponsePropertyMinPropertiesDecreasedId,
-				[]any{propertyFullName(p.propertyPath, p.propertyName), minPropertiesDiff.From, minPropertiesDiff.To, info.responseStatus},
+				[]any{schemawalk.PropertyFullName(p.propertyPath, p.propertyName), minPropertiesDiff.From, minPropertiesDiff.To, info.responseStatus},
 				"",
 			).WithSources(propBaseSource, propRevisionSource))
 		})
diff --git a/checker/check_response_property_multiple_of_updated.go b/checker/check_response_property_multiple_of_updated.go
index 78552e9a..bee00fc4 100644
--- a/checker/check_response_property_multiple_of_updated.go
+++ b/checker/check_response_property_multiple_of_updated.go
@@ -1,6 +1,8 @@
 package checker
 
 import (
+	"github.com/oasdiff/oasdiff/checker/location"
+	"github.com/oasdiff/oasdiff/checker/schemawalk"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -18,7 +20,7 @@ func ResponsePropertyMultipleOfUpdatedCheck(diffReport *diff.Diff, operationsSou
 
 	walkModifiedResponseSchemas(diffReport, operationsSources, config, func(info mediaTypeInfo) {
 		if multipleOfDiff := info.schemaDiff.MultipleOfDiff; multipleOfDiff != nil && multipleOfDiff.From != nil {
-			baseSource, revisionSource := SchemaFieldSources(operationsSources, info.operationItem, info.schemaDiff, "multipleOf")
+			baseSource, revisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, info.schemaDiff, "multipleOf")
 			switch {
 			case multipleOfDiff.To == nil:
 				result = append(result, info.newChange(
@@ -47,8 +49,8 @@ func ResponsePropertyMultipleOfUpdatedCheck(diffReport *diff.Diff, operationsSou
 				return
 			}
 
-			propName := propertyFullName(p.propertyPath, p.propertyName)
-			propBaseSource, propRevisionSource := SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "multipleOf")
+			propName := schemawalk.PropertyFullName(p.propertyPath, p.propertyName)
+			propBaseSource, propRevisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "multipleOf")
 			switch {
 			case multipleOfDiff.To == nil:
 				result = append(result, p.newChange(
diff --git a/checker/check_response_property_one_of_updated.go b/checker/check_response_property_one_of_updated.go
index c2ee031e..37e0fe23 100644
--- a/checker/check_response_property_one_of_updated.go
+++ b/checker/check_response_property_one_of_updated.go
@@ -1,6 +1,8 @@
 package checker
 
 import (
+	"github.com/oasdiff/oasdiff/checker/location"
+	"github.com/oasdiff/oasdiff/checker/schemawalk"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -18,12 +20,12 @@ func ResponsePropertyOneOfUpdated(diffReport *diff.Diff, operationsSources *diff
 
 		if info.schemaDiff.OneOfDiff != nil {
 			if added := info.schemaDiff.OneOfDiff.Added; len(added) > 0 {
-				baseSource, revisionSource := SubschemaSources(operationsSources, info.operationItem, info.schemaDiff, "oneOf", -1, added[0].Index)
+				baseSource, revisionSource := location.SubschemaSources(operationsSources, info.operationItem, info.schemaDiff, "oneOf", -1, added[0].Index)
 				result = append(result, info.newChange(ResponseBodyOneOfAddedId, []any{added.String(), info.responseStatus}, "").
 					WithSources(baseSource, revisionSource))
 			}
 			if deleted := info.schemaDiff.OneOfDiff.Deleted; len(deleted) > 0 {
-				baseSource, revisionSource := SubschemaSources(operationsSources, info.operationItem, info.schemaDiff, "oneOf", deleted[0].Index, -1)
+				baseSource, revisionSource := location.SubschemaSources(operationsSources, info.operationItem, info.schemaDiff, "oneOf", deleted[0].Index, -1)
 				result = append(result, info.newChange(ResponseBodyOneOfRemovedId, []any{deleted.String(), info.responseStatus}, "").
 					WithSources(baseSource, revisionSource))
 			}
@@ -33,15 +35,15 @@ func ResponsePropertyOneOfUpdated(diffReport *diff.Diff, operationsSources *diff
 			if p.propertyDiff.OneOfDiff == nil {
 				return
 			}
-			propName := propertyFullName(p.propertyPath, p.propertyName)
+			propName := schemawalk.PropertyFullName(p.propertyPath, p.propertyName)
 
 			if added := p.propertyDiff.OneOfDiff.Added; len(added) > 0 {
-				propBaseSource, propRevisionSource := SubschemaSources(operationsSources, info.operationItem, p.propertyDiff, "oneOf", -1, added[0].Index)
+				propBaseSource, propRevisionSource := location.SubschemaSources(operationsSources, info.operationItem, p.propertyDiff, "oneOf", -1, added[0].Index)
 				result = append(result, p.newChange(ResponsePropertyOneOfAddedId, []any{added.String(), propName, info.responseStatus}, "").
 					WithSources(propBaseSource, propRevisionSource))
 			}
 			if deleted := p.propertyDiff.OneOfDiff.Deleted; len(deleted) > 0 {
-				propBaseSource, propRevisionSource := SubschemaSources(operationsSources, info.operationItem, p.propertyDiff, "oneOf", deleted[0].Index, -1)
+				propBaseSource, propRevisionSource := location.SubschemaSources(operationsSources, info.operationItem, p.propertyDiff, "oneOf", deleted[0].Index, -1)
 				result = append(result, p.newChange(ResponsePropertyOneOfRemovedId, []any{deleted.String(), propName, info.responseStatus}, "").
 					WithSources(propBaseSource, propRevisionSource))
 			}
diff --git a/checker/check_response_property_pattern_properties_updated.go b/checker/check_response_property_pattern_properties_updated.go
index 6cafaf37..bdaf1a37 100644
--- a/checker/check_response_property_pattern_properties_updated.go
+++ b/checker/check_response_property_pattern_properties_updated.go
@@ -1,6 +1,8 @@
 package checker
 
 import (
+	"github.com/oasdiff/oasdiff/checker/location"
+	"github.com/oasdiff/oasdiff/checker/schemawalk"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -18,12 +20,12 @@ func ResponsePropertyPatternPropertiesUpdatedCheck(diffReport *diff.Diff, operat
 		if info.schemaDiff.PatternPropertiesDiff != nil {
 			patPropsDiff := info.schemaDiff.PatternPropertiesDiff
 			for _, pattern := range patPropsDiff.Added {
-				revisionSource := schemaMapItemSource(operationsSources, info.operationItem.Revision, patPropsDiff.Revision, pattern)
+				revisionSource := location.SchemaMapItemSource(operationsSources, info.operationItem.Revision, patPropsDiff.Revision, pattern)
 				result = append(result, info.newChange(ResponseBodyPatternPropertyAddedId, []any{pattern, info.responseStatus}, "").
 					WithSources(nil, revisionSource))
 			}
 			for _, pattern := range patPropsDiff.Deleted {
-				baseSource := schemaMapItemSource(operationsSources, info.operationItem.Base, patPropsDiff.Base, pattern)
+				baseSource := location.SchemaMapItemSource(operationsSources, info.operationItem.Base, patPropsDiff.Base, pattern)
 				result = append(result, info.newChange(ResponseBodyPatternPropertyRemovedId, []any{pattern, info.responseStatus}, "").
 					WithSources(baseSource, nil))
 			}
@@ -33,15 +35,15 @@ func ResponsePropertyPatternPropertiesUpdatedCheck(diffReport *diff.Diff, operat
 			if p.propertyDiff.PatternPropertiesDiff == nil {
 				return
 			}
-			propName := propertyFullName(p.propertyPath, p.propertyName)
+			propName := schemawalk.PropertyFullName(p.propertyPath, p.propertyName)
 			patPropsDiff := p.propertyDiff.PatternPropertiesDiff
 			for _, pattern := range patPropsDiff.Added {
-				revisionSource := schemaMapItemSource(operationsSources, info.operationItem.Revision, patPropsDiff.Revision, pattern)
+				revisionSource := location.SchemaMapItemSource(operationsSources, info.operationItem.Revision, patPropsDiff.Revision, pattern)
 				result = append(result, p.newChange(ResponsePropertyPatternPropertyAddedId, []any{pattern, propName, info.responseStatus}, "").
 					WithSources(nil, revisionSource))
 			}
 			for _, pattern := range patPropsDiff.Deleted {
-				baseSource := schemaMapItemSource(operationsSources, info.operationItem.Base, patPropsDiff.Base, pattern)
+				baseSource := location.SchemaMapItemSource(operationsSources, info.operationItem.Base, patPropsDiff.Base, pattern)
 				result = append(result, p.newChange(ResponsePropertyPatternPropertyRemovedId, []any{pattern, propName, info.responseStatus}, "").
 					WithSources(baseSource, nil))
 			}
diff --git a/checker/check_response_property_prefix_items_updated.go b/checker/check_response_property_prefix_items_updated.go
index 1c2beb7f..7195ae9f 100644
--- a/checker/check_response_property_prefix_items_updated.go
+++ b/checker/check_response_property_prefix_items_updated.go
@@ -1,6 +1,8 @@
 package checker
 
 import (
+	"github.com/oasdiff/oasdiff/checker/location"
+	"github.com/oasdiff/oasdiff/checker/schemawalk"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -16,7 +18,7 @@ func ResponsePropertyPrefixItemsUpdatedCheck(diffReport *diff.Diff, operationsSo
 
 	walkModifiedResponseSchemas(diffReport, operationsSources, config, func(info mediaTypeInfo) {
 		if prefixItemsChangedContract(info.schemaDiff) {
-			baseSource, revisionSource := SchemaFieldSources(operationsSources, info.operationItem, info.schemaDiff, "prefixItems")
+			baseSource, revisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, info.schemaDiff, "prefixItems")
 			if len(info.schemaDiff.PrefixItemsDiff.Added) > 0 {
 				result = append(result, info.newChange(ResponseBodyPrefixItemsAddedId, []any{info.schemaDiff.PrefixItemsDiff.Added.String(), info.responseStatus}, PrefixItemsChangedCommentId).
 					WithSources(nil, revisionSource))
@@ -31,8 +33,8 @@ func ResponsePropertyPrefixItemsUpdatedCheck(diffReport *diff.Diff, operationsSo
 			if !prefixItemsChangedContract(p.propertyDiff) {
 				return
 			}
-			propName := propertyFullName(p.propertyPath, p.propertyName)
-			propBaseSource, propRevisionSource := SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "prefixItems")
+			propName := schemawalk.PropertyFullName(p.propertyPath, p.propertyName)
+			propBaseSource, propRevisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "prefixItems")
 
 			if len(p.propertyDiff.PrefixItemsDiff.Added) > 0 {
 				result = append(result, p.newChange(ResponsePropertyPrefixItemsAddedId, []any{p.propertyDiff.PrefixItemsDiff.Added.String(), propName, info.responseStatus}, PrefixItemsChangedCommentId).
diff --git a/checker/check_response_property_property_names_updated.go b/checker/check_response_property_property_names_updated.go
index 5054bf1c..dee86e18 100644
--- a/checker/check_response_property_property_names_updated.go
+++ b/checker/check_response_property_property_names_updated.go
@@ -1,6 +1,8 @@
 package checker
 
 import (
+	"github.com/oasdiff/oasdiff/checker/location"
+	"github.com/oasdiff/oasdiff/checker/schemawalk"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -16,7 +18,7 @@ func ResponsePropertyPropertyNamesUpdatedCheck(diffReport *diff.Diff, operations
 
 	walkModifiedResponseSchemas(diffReport, operationsSources, config, func(info mediaTypeInfo) {
 		if info.schemaDiff.PropertyNamesDiff != nil {
-			baseSource, revisionSource := SchemaFieldSources(operationsSources, info.operationItem, info.schemaDiff, "propertyNames")
+			baseSource, revisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, info.schemaDiff, "propertyNames")
 			if info.schemaDiff.PropertyNamesDiff.SchemaAdded {
 				result = append(result, info.newChange(ResponseBodyPropertyNamesAddedId, []any{info.responseStatus}, "").
 					WithSources(nil, revisionSource))
@@ -31,8 +33,8 @@ func ResponsePropertyPropertyNamesUpdatedCheck(diffReport *diff.Diff, operations
 			if p.propertyDiff.PropertyNamesDiff == nil {
 				return
 			}
-			propName := propertyFullName(p.propertyPath, p.propertyName)
-			propBaseSource, propRevisionSource := SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "propertyNames")
+			propName := schemawalk.PropertyFullName(p.propertyPath, p.propertyName)
+			propBaseSource, propRevisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "propertyNames")
 			if p.propertyDiff.PropertyNamesDiff.SchemaAdded {
 				result = append(result, p.newChange(ResponsePropertyPropertyNamesAddedId, []any{propName, info.responseStatus}, "").
 					WithSources(nil, propRevisionSource))
diff --git a/checker/check_response_property_type_changed.go b/checker/check_response_property_type_changed.go
index 33c409fa..4734b2d6 100644
--- a/checker/check_response_property_type_changed.go
+++ b/checker/check_response_property_type_changed.go
@@ -1,6 +1,8 @@
 package checker
 
 import (
+	"github.com/oasdiff/oasdiff/checker/location"
+	"github.com/oasdiff/oasdiff/checker/schemawalk"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -50,7 +52,7 @@ func ResponsePropertyTypeChangedCheck(diffReport *diff.Diff, operationsSources *
 		if !typeDiff.Empty() || !formatDiff.Empty() {
 			id, comment := responseTypeChangeId(typeDiff, formatDiff, isStronglyTyped(info.mediaType), TypeChangeLooselyTypedCommentId, schemaDiff,
 				ResponseBodyTypeSpecializedId, ResponseBodyTypeCompatibleId, ResponseBodyTypeGeneralizedId, ResponseBodyTypeChangedId)
-			baseSource, revisionSource := SchemaFieldSources(operationsSources, info.operationItem, schemaDiff, "type")
+			baseSource, revisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, schemaDiff, "type")
 			result = append(result, info.newChange(
 				id,
 				[]any{getTypeFormatDimension(schemaDiff), getBaseTypeFormat(schemaDiff), getRevisionTypeFormat(schemaDiff), info.responseStatus},
@@ -70,10 +72,10 @@ func ResponsePropertyTypeChangedCheck(diffReport *diff.Diff, operationsSources *
 			if !propTypeDiff.Empty() || !propFormatDiff.Empty() {
 				id, comment := responseTypeChangeId(propTypeDiff, propFormatDiff, isStronglyTyped(info.mediaType), TypeChangeLooselyTypedCommentId, propSchemaDiff,
 					ResponsePropertyTypeSpecializedId, ResponsePropertyTypeCompatibleId, ResponsePropertyTypeGeneralizedId, ResponsePropertyTypeChangedId)
-				propBaseSource, propRevisionSource := SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "type")
+				propBaseSource, propRevisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "type")
 				result = append(result, p.newChange(
 					id,
-					[]any{propertyFullName(p.propertyPath, p.propertyName), getTypeFormatDimension(propSchemaDiff), getBaseTypeFormat(propSchemaDiff), getRevisionTypeFormat(propSchemaDiff), info.responseStatus},
+					[]any{schemawalk.PropertyFullName(p.propertyPath, p.propertyName), getTypeFormatDimension(propSchemaDiff), getBaseTypeFormat(propSchemaDiff), getRevisionTypeFormat(propSchemaDiff), info.responseStatus},
 					comment,
 				).WithSources(propBaseSource, propRevisionSource))
 			}
diff --git a/checker/check_response_property_unevaluated_updated.go b/checker/check_response_property_unevaluated_updated.go
index 0fac2b3f..8e154203 100644
--- a/checker/check_response_property_unevaluated_updated.go
+++ b/checker/check_response_property_unevaluated_updated.go
@@ -1,6 +1,8 @@
 package checker
 
 import (
+	"github.com/oasdiff/oasdiff/checker/location"
+	"github.com/oasdiff/oasdiff/checker/schemawalk"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -21,7 +23,7 @@ func ResponsePropertyUnevaluatedUpdatedCheck(diffReport *diff.Diff, operationsSo
 
 	walkModifiedResponseSchemas(diffReport, operationsSources, config, func(info mediaTypeInfo) {
 		if info.schemaDiff.UnevaluatedItemsDiff != nil {
-			baseSource, revisionSource := SchemaFieldSources(operationsSources, info.operationItem, info.schemaDiff, "unevaluatedItems")
+			baseSource, revisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, info.schemaDiff, "unevaluatedItems")
 			if info.schemaDiff.UnevaluatedItemsDiff.SchemaAdded {
 				result = append(result, info.newChange(ResponseBodyUnevaluatedItemsAddedId, []any{info.responseStatus}, "").
 					WithSources(nil, revisionSource))
@@ -33,7 +35,7 @@ func ResponsePropertyUnevaluatedUpdatedCheck(diffReport *diff.Diff, operationsSo
 		}
 
 		if info.schemaDiff.UnevaluatedPropertiesDiff != nil {
-			baseSource, revisionSource := SchemaFieldSources(operationsSources, info.operationItem, info.schemaDiff, "unevaluatedProperties")
+			baseSource, revisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, info.schemaDiff, "unevaluatedProperties")
 			if info.schemaDiff.UnevaluatedPropertiesDiff.SchemaAdded {
 				result = append(result, info.newChange(ResponseBodyUnevaluatedPropertiesAddedId, []any{info.responseStatus}, "").
 					WithSources(nil, revisionSource))
@@ -45,10 +47,10 @@ func ResponsePropertyUnevaluatedUpdatedCheck(diffReport *diff.Diff, operationsSo
 		}
 
 		info.walkProperties(func(p propertyInfo) {
-			propName := propertyFullName(p.propertyPath, p.propertyName)
+			propName := schemawalk.PropertyFullName(p.propertyPath, p.propertyName)
 
 			if p.propertyDiff.UnevaluatedItemsDiff != nil {
-				propBaseSource, propRevisionSource := SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "unevaluatedItems")
+				propBaseSource, propRevisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "unevaluatedItems")
 				if p.propertyDiff.UnevaluatedItemsDiff.SchemaAdded {
 					result = append(result, p.newChange(ResponsePropertyUnevaluatedItemsAddedId, []any{propName, info.responseStatus}, "").
 						WithSources(nil, propRevisionSource))
@@ -60,7 +62,7 @@ func ResponsePropertyUnevaluatedUpdatedCheck(diffReport *diff.Diff, operationsSo
 			}
 
 			if p.propertyDiff.UnevaluatedPropertiesDiff != nil {
-				propBaseSource, propRevisionSource := SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "unevaluatedProperties")
+				propBaseSource, propRevisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "unevaluatedProperties")
 				if p.propertyDiff.UnevaluatedPropertiesDiff.SchemaAdded {
 					result = append(result, p.newChange(ResponsePropertyUnevaluatedPropertiesAddedId, []any{propName, info.responseStatus}, "").
 						WithSources(nil, propRevisionSource))
diff --git a/checker/check_response_property_unique_items_unset.go b/checker/check_response_property_unique_items_unset.go
index 2644e099..b4f4183a 100644
--- a/checker/check_response_property_unique_items_unset.go
+++ b/checker/check_response_property_unique_items_unset.go
@@ -1,6 +1,8 @@
 package checker
 
 import (
+	"github.com/oasdiff/oasdiff/checker/location"
+	"github.com/oasdiff/oasdiff/checker/schemawalk"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -15,7 +17,7 @@ func ResponsePropertyUniqueItemsUnsetCheck(diffReport *diff.Diff, operationsSour
 	walkModifiedResponseSchemas(diffReport, operationsSources, config, func(info mediaTypeInfo) {
 		if uniqueItemsDiff := info.schemaDiff.UniqueItemsDiff; uniqueItemsDiff != nil &&
 			uniqueItemsDiff.To == false {
-			baseSource, revisionSource := SchemaFieldSources(operationsSources, info.operationItem, info.schemaDiff, "uniqueItems")
+			baseSource, revisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, info.schemaDiff, "uniqueItems")
 			result = append(result, info.newChange(
 				ResponseBodyUniqueItemsUnsetId,
 				[]any{},
@@ -29,10 +31,10 @@ func ResponsePropertyUniqueItemsUnsetCheck(diffReport *diff.Diff, operationsSour
 				return
 			}
 
-			propBaseSource, propRevisionSource := SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "uniqueItems")
+			propBaseSource, propRevisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "uniqueItems")
 			result = append(result, p.newChange(
 				ResponsePropertyUniqueItemsUnsetId,
-				[]any{propertyFullName(p.propertyPath, p.propertyName), info.responseStatus},
+				[]any{schemawalk.PropertyFullName(p.propertyPath, p.propertyName), info.responseStatus},
 				"",
 			).WithSources(propBaseSource, propRevisionSource))
 		})
diff --git a/checker/check_response_required_property_updated.go b/checker/check_response_required_property_updated.go
index cc46dfbd..3a1393f9 100644
--- a/checker/check_response_required_property_updated.go
+++ b/checker/check_response_required_property_updated.go
@@ -4,6 +4,8 @@ import (
 	"slices"
 
 	"github.com/getkin/kin-openapi/openapi3"
+	"github.com/oasdiff/oasdiff/checker/location"
+	"github.com/oasdiff/oasdiff/checker/schemawalk"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -38,11 +40,9 @@ func ResponseRequiredPropertyUpdatedCheck(diffReport *diff.Diff, operationsSourc
 			result = append(result, info.newChange(id, nil, comment).WithSources(nil, nil))
 		}
 
-		// checkDeletedPropertiesDiff / checkAddedPropertiesDiff walk
-		// properties that were dropped or introduced entirely, not just
-		// modified ones — different from info.walkProperties, which
-		// delegates to checkModifiedPropertiesDiff. Used directly here.
-		checkDeletedPropertiesDiff(
+		// info.walkProperties reports modified properties only, so the added
+		// and removed ones are walked here.
+		schemawalk.DeletedProperties(
 			info.schemaDiff,
 			func(propertyPath string, propertyName string, propertyItem *openapi3.Schema, parent *diff.SchemaDiff, underAllOf bool) {
 				id := ResponseRequiredPropertyRemovedId
@@ -63,14 +63,14 @@ func ResponseRequiredPropertyUpdatedCheck(diffReport *diff.Diff, operationsSourc
 					return
 				}
 
-				baseSource := propertySource(operationsSources, info.operationItem.Base, propertyItem)
+				baseSource := location.PropertySource(operationsSources, info.operationItem.Base, propertyItem)
 				result = append(result, info.newChange(
 					id,
-					[]any{propertyFullName(propertyPath, propertyName), info.responseStatus},
+					[]any{schemawalk.PropertyFullName(propertyPath, propertyName), info.responseStatus},
 					"",
-				).WithSchema(parent).WithDisclaimers(allOfDisclaimers(underAllOf, nil)).WithSources(baseSource, nil))
+				).WithSchema(info.schemaDiff, parent, schemawalk.PropertyFullName(propertyPath, propertyName)).WithDisclaimers(allOfDisclaimers(underAllOf, nil)).WithSources(baseSource, nil))
 			})
-		checkAddedPropertiesDiff(
+		schemawalk.AddedProperties(
 			info.schemaDiff,
 			func(propertyPath string, propertyName string, propertyItem *openapi3.Schema, parent *diff.SchemaDiff, underAllOf bool) {
 				id := ResponseRequiredPropertyAddedId
@@ -82,12 +82,12 @@ func ResponseRequiredPropertyUpdatedCheck(diffReport *diff.Diff, operationsSourc
 					return
 				}
 
-				revisionSource := propertySource(operationsSources, info.operationItem.Revision, propertyItem)
+				revisionSource := location.PropertySource(operationsSources, info.operationItem.Revision, propertyItem)
 				result = append(result, info.newChange(
 					id,
-					[]any{propertyFullName(propertyPath, propertyName), info.responseStatus},
+					[]any{schemawalk.PropertyFullName(propertyPath, propertyName), info.responseStatus},
 					"",
-				).WithSchema(parent).WithDisclaimers(allOfDisclaimers(underAllOf, nil)).WithSources(nil, revisionSource))
+				).WithSchema(info.schemaDiff, parent, schemawalk.PropertyFullName(propertyPath, propertyName)).WithDisclaimers(allOfDisclaimers(underAllOf, nil)).WithSources(nil, revisionSource))
 			})
 	})
 
diff --git a/checker/check_response_required_property_write_only_read_only.go b/checker/check_response_required_property_write_only_read_only.go
index f81ca4c9..44e10fb5 100644
--- a/checker/check_response_required_property_write_only_read_only.go
+++ b/checker/check_response_required_property_write_only_read_only.go
@@ -3,6 +3,8 @@ package checker
 import (
 	"slices"
 
+	"github.com/oasdiff/oasdiff/checker/location"
+	"github.com/oasdiff/oasdiff/checker/schemawalk"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -27,10 +29,10 @@ func ResponseRequiredPropertyWriteOnlyReadOnlyCheck(diffReport *diff.Diff, opera
 				return
 			}
 
-			propName := propertyFullName(p.propertyPath, p.propertyName)
+			propName := schemawalk.PropertyFullName(p.propertyPath, p.propertyName)
 
 			if writeOnlyDiff := p.propertyDiff.WriteOnlyDiff; writeOnlyDiff != nil {
-				propBaseSource, propRevisionSource := SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "writeOnly")
+				propBaseSource, propRevisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "writeOnly")
 				id := ResponseRequiredPropertyBecameNonWriteOnlyId
 				if writeOnlyDiff.To == true {
 					id = ResponseRequiredPropertyBecameWriteOnlyId
@@ -43,7 +45,7 @@ func ResponseRequiredPropertyWriteOnlyReadOnlyCheck(diffReport *diff.Diff, opera
 			}
 
 			if readOnlyDiff := p.propertyDiff.ReadOnlyDiff; readOnlyDiff != nil {
-				propBaseSource, propRevisionSource := SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "readOnly")
+				propBaseSource, propRevisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "readOnly")
 				id := ResponseRequiredPropertyBecameNonReadOnlyId
 				if readOnlyDiff.To == true {
 					id = ResponseRequiredPropertyBecameReadOnlyId
diff --git a/checker/check_response_status_updated.go b/checker/check_response_status_updated.go
index d1194b1a..f7748ad7 100644
--- a/checker/check_response_status_updated.go
+++ b/checker/check_response_status_updated.go
@@ -4,7 +4,7 @@ import (
 	"strconv"
 	"strings"
 
-	"github.com/getkin/kin-openapi/openapi3"
+	"github.com/oasdiff/oasdiff/checker/location"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -31,28 +31,6 @@ func ResponseNonSuccessStatusUpdatedCheck(diffReport *diff.Diff, operationsSourc
 	return responseStatusUpdated(diffReport, operationsSources, config, notSuccess, ResponseNonSuccessStatusRemovedId)
 }
 
-// responseSource returns a Source for a specific response status code within an operation.
-// Falls back to the "responses" field location if the specific status has no origin data.
-func responseSource(operationsSources *diff.OperationsSourcesMap, op *openapi3.Operation, responseStatus string) *Source {
-	if op == nil {
-		return nil
-	}
-
-	if op.Responses != nil {
-		if responseRef := op.Responses.Value(responseStatus); responseRef != nil {
-			if responseRef.Value != nil && responseRef.Value.Origin != nil {
-				return NewSourceFromOrigin(operationsSources, op, responseRef.Value.Origin)
-			}
-		}
-	}
-
-	// Fall back to "responses" field within the operation
-	if op.Origin == nil {
-		return nil
-	}
-	return NewSourceFromField(operationsSources, op, op.Origin, "responses")
-}
-
 func responseStatusUpdated(diffReport *diff.Diff, operationsSources *diff.OperationsSourcesMap, config *Config, filter func(int) bool, id string) Changes {
 	result := make(Changes, 0)
 	if diffReport.PathsDiff == nil {
@@ -77,7 +55,7 @@ func responseStatusUpdated(diffReport *diff.Diff, operationsSources *diff.Operat
 				}
 
 				if filter(status) {
-					baseSource := responseSource(operationsSources, operationItem.Base, responseStatus)
+					baseSource := location.ResponseSource(operationsSources, operationItem.Base, responseStatus)
 					var revisionSource *Source
 					result = append(result, opInfo.NewApiChange(
 						id,
@@ -96,7 +74,7 @@ func responseStatusUpdated(diffReport *diff.Diff, operationsSources *diff.Operat
 
 				if filter(status) {
 					var baseSource *Source
-					revisionSource := responseSource(operationsSources, operationItem.Revision, responseStatus)
+					revisionSource := location.ResponseSource(operationsSources, operationItem.Revision, responseStatus)
 					result = append(result, opInfo.NewApiChange(
 						addedId,
 						[]any{responseStatus},
diff --git a/checker/check_schema_became_false.go b/checker/check_schema_became_false.go
index 0dcad0d0..7572d2c8 100644
--- a/checker/check_schema_became_false.go
+++ b/checker/check_schema_became_false.go
@@ -3,6 +3,8 @@ package checker
 import (
 	"github.com/getkin/kin-openapi/openapi3"
 
+	"github.com/oasdiff/oasdiff/checker/location"
+	"github.com/oasdiff/oasdiff/checker/schemawalk"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -84,31 +86,31 @@ func RequestPropertySchemaBecameFalseCheck(diffReport *diff.Diff, operationsSour
 
 	walkModifiedRequestBodySchemas(diffReport, operationsSources, config, func(info mediaTypeInfo) {
 		if id := falseSchemaChangeId(info.schemaDiff, RequestBodySchemaBecameFalseId, RequestBodySchemaBecameNotFalseId); id != "" {
-			baseSource, revisionSource := SchemaFieldSources(operationsSources, info.operationItem, info.schemaDiff, "type")
+			baseSource, revisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, info.schemaDiff, "type")
 			result = append(result, info.newChange(id, nil, "").
 				WithSources(baseSource, revisionSource))
 		}
 
 		if id := falseItemsChangeId(info.schemaDiff, RequestPropertySchemaBecameFalseId, RequestPropertySchemaBecameNotFalseId); id != "" {
-			baseSource, revisionSource := SchemaFieldSources(operationsSources, info.operationItem, info.schemaDiff, "items")
+			baseSource, revisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, info.schemaDiff, "items")
 			result = append(result, info.newChange(id, []any{"items"}, "").
 				WithSources(baseSource, revisionSource))
 		}
 
 		info.walkProperties(func(p propertyInfo) {
 			if id := falseSchemaChangeId(p.propertyDiff, RequestPropertySchemaBecameFalseId, RequestPropertySchemaBecameNotFalseId); id != "" {
-				propBaseSource, propRevisionSource := SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "type")
+				propBaseSource, propRevisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "type")
 				result = append(result, p.newChange(
 					id,
-					[]any{propertyFullName(p.propertyPath, p.propertyName)},
+					[]any{schemawalk.PropertyFullName(p.propertyPath, p.propertyName)},
 					"",
 				).WithSources(propBaseSource, propRevisionSource))
 			}
 			if id := falseItemsChangeId(p.propertyDiff, RequestPropertySchemaBecameFalseId, RequestPropertySchemaBecameNotFalseId); id != "" {
-				propBaseSource, propRevisionSource := SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "items")
+				propBaseSource, propRevisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "items")
 				result = append(result, p.newChange(
 					id,
-					[]any{propertyFullName(p.propertyPath, p.propertyName, "items")},
+					[]any{schemawalk.PropertyFullName(p.propertyPath, p.propertyName, "items")},
 					"",
 				).WithSources(propBaseSource, propRevisionSource))
 			}
@@ -123,31 +125,31 @@ func ResponsePropertySchemaBecameFalseCheck(diffReport *diff.Diff, operationsSou
 
 	walkModifiedResponseSchemas(diffReport, operationsSources, config, func(info mediaTypeInfo) {
 		if id := falseSchemaChangeId(info.schemaDiff, ResponseBodySchemaBecameFalseId, ResponseBodySchemaBecameNotFalseId); id != "" {
-			baseSource, revisionSource := SchemaFieldSources(operationsSources, info.operationItem, info.schemaDiff, "type")
+			baseSource, revisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, info.schemaDiff, "type")
 			result = append(result, info.newChange(id, nil, falseSchemaComment(id)).
 				WithSources(baseSource, revisionSource))
 		}
 
 		if id := falseItemsChangeId(info.schemaDiff, ResponsePropertySchemaBecameFalseId, ResponsePropertySchemaBecameNotFalseId); id != "" {
-			baseSource, revisionSource := SchemaFieldSources(operationsSources, info.operationItem, info.schemaDiff, "items")
+			baseSource, revisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, info.schemaDiff, "items")
 			result = append(result, info.newChange(id, []any{"items", info.responseStatus}, falseSchemaComment(id)).
 				WithSources(baseSource, revisionSource))
 		}
 
 		info.walkProperties(func(p propertyInfo) {
 			if id := falseSchemaChangeId(p.propertyDiff, ResponsePropertySchemaBecameFalseId, ResponsePropertySchemaBecameNotFalseId); id != "" {
-				propBaseSource, propRevisionSource := SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "type")
+				propBaseSource, propRevisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "type")
 				result = append(result, p.newChange(
 					id,
-					[]any{propertyFullName(p.propertyPath, p.propertyName), info.responseStatus},
+					[]any{schemawalk.PropertyFullName(p.propertyPath, p.propertyName), info.responseStatus},
 					falseSchemaComment(id),
 				).WithSources(propBaseSource, propRevisionSource))
 			}
 			if id := falseItemsChangeId(p.propertyDiff, ResponsePropertySchemaBecameFalseId, ResponsePropertySchemaBecameNotFalseId); id != "" {
-				propBaseSource, propRevisionSource := SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "items")
+				propBaseSource, propRevisionSource := location.SchemaFieldSources(operationsSources, info.operationItem, p.propertyDiff, "items")
 				result = append(result, p.newChange(
 					id,
-					[]any{propertyFullName(p.propertyPath, p.propertyName, "items"), info.responseStatus},
+					[]any{schemawalk.PropertyFullName(p.propertyPath, p.propertyName, "items"), info.responseStatus},
 					falseSchemaComment(id),
 				).WithSources(propBaseSource, propRevisionSource))
 			}
@@ -166,24 +168,24 @@ func RequestParameterSchemaBecameFalseCheck(diffReport *diff.Diff, operationsSou
 		}
 
 		if id := falseSchemaChangeId(p.paramDiff.SchemaDiff, RequestParameterSchemaBecameFalseId, RequestParameterSchemaBecameNotFalseId); id != "" {
-			baseSource, revisionSource := SchemaFieldSources(operationsSources, p.opInfo.methodDiff, p.paramDiff.SchemaDiff, "type")
+			baseSource, revisionSource := location.SchemaFieldSources(operationsSources, p.opInfo.methodDiff, p.paramDiff.SchemaDiff, "type")
 			result = append(result, p.opInfo.NewApiChange(
 				id,
 				[]any{p.location, p.name},
 				"",
-			).WithSchema(p.paramDiff.SchemaDiff).WithSources(baseSource, revisionSource))
+			).WithSchema(p.paramDiff.SchemaDiff, p.paramDiff.SchemaDiff, "").WithSources(baseSource, revisionSource))
 		}
 
-		checkModifiedPropertiesDiff(
+		schemawalk.ModifiedProperties(
 			p.paramDiff.SchemaDiff,
 			func(propertyPath string, propertyName string, propertyDiff *diff.SchemaDiff, parent *diff.SchemaDiff) {
 				if id := falseSchemaChangeId(propertyDiff, RequestParameterPropertySchemaBecameFalseId, RequestParameterPropertySchemaBecameNotFalseId); id != "" {
-					baseSource, revisionSource := SchemaFieldSources(operationsSources, p.opInfo.methodDiff, propertyDiff, "type")
+					baseSource, revisionSource := location.SchemaFieldSources(operationsSources, p.opInfo.methodDiff, propertyDiff, "type")
 					result = append(result, p.opInfo.NewApiChange(
 						id,
-						[]any{propertyFullName(propertyPath, propertyName), p.location, p.name},
+						[]any{schemawalk.PropertyFullName(propertyPath, propertyName), p.location, p.name},
 						"",
-					).WithSchema(propertyDiff).WithSources(baseSource, revisionSource))
+					).WithSchema(p.paramDiff.SchemaDiff, propertyDiff, schemawalk.PropertyFullName(propertyPath, propertyName)).WithSources(baseSource, revisionSource))
 				}
 			})
 	})
@@ -199,12 +201,12 @@ func ResponseHeaderSchemaBecameFalseCheck(diffReport *diff.Diff, operationsSourc
 			return
 		}
 		if id := falseSchemaChangeId(h.headerDiff.SchemaDiff, ResponseHeaderSchemaBecameFalseId, ResponseHeaderSchemaBecameNotFalseId); id != "" {
-			baseSource, revisionSource := SchemaFieldSources(operationsSources, h.opInfo.methodDiff, h.headerDiff.SchemaDiff, "type")
+			baseSource, revisionSource := location.SchemaFieldSources(operationsSources, h.opInfo.methodDiff, h.headerDiff.SchemaDiff, "type")
 			result = append(result, h.opInfo.NewApiChange(
 				id,
 				[]any{h.name, h.responseStatus},
 				"",
-			).WithSchema(h.headerDiff.SchemaDiff).WithSources(baseSource, revisionSource))
+			).WithSchema(h.headerDiff.SchemaDiff, h.headerDiff.SchemaDiff, "").WithSources(baseSource, revisionSource))
 		}
 	})
 
diff --git a/checker/check_types.go b/checker/check_types.go
index a617d31c..0a599d10 100644
--- a/checker/check_types.go
+++ b/checker/check_types.go
@@ -193,9 +193,6 @@ func isFormatContained(revisionType *openapi3.Types, to, from any) bool {
 		return (to == "int64" && from == "int32") ||
 			(to == "bigint" && from == "int32") ||
 			(to == "bigint" && from == "int64")
-	case "string":
-		return (to == "date-time" && from == "date") ||
-			(to == "date-time" && from == "time")
 	}
 
 	return false
diff --git a/checker/check_types_test.go b/checker/check_types_test.go
index 4719474a..415f1814 100644
--- a/checker/check_types_test.go
+++ b/checker/check_types_test.go
@@ -204,3 +204,12 @@ func TestIsJsonMediaType(t *testing.T) {
 	require.False(t, isJsonMediaType("application/json-patch")) // Note: Differs from application/json-patch+json
 	require.False(t, isJsonMediaType(""))
 }
+
+// A date is not a valid date-time, and neither is a time: the value sets are
+// disjoint, so changing the format between them is breaking in either direction.
+func TestStringFormatToDateTimeBreaking(t *testing.T) {
+	for _, from := range []string{"date", "time"} {
+		formatDiff := &diff.ValueDiff{From: from, To: "date-time"}
+		breaking(t, nil, formatDiff, false, &openapi3.Types{"string"})
+	}
+}
diff --git a/checker/check_webhook_updated.go b/checker/check_webhook_updated.go
index 99cdaba5..0432adfa 100644
--- a/checker/check_webhook_updated.go
+++ b/checker/check_webhook_updated.go
@@ -1,6 +1,7 @@
 package checker
 
 import (
+	"github.com/oasdiff/oasdiff/checker/location"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -20,7 +21,7 @@ func WebhookUpdatedCheck(diffReport *diff.Diff, operationsSources *diff.Operatio
 	for _, addedWebhook := range diffReport.WebhooksDiff.Added {
 		var revisionSource *Source
 		if pathItem := diffReport.WebhooksDiff.Revision[addedWebhook]; pathItem != nil {
-			revisionSource = sourceFromOrigin(pathItem.Origin)
+			revisionSource = location.SourceFromOrigin(pathItem.Origin)
 		}
 		result = append(result, ComponentChange{
 			Id:        WebhookAddedId,
@@ -33,7 +34,7 @@ func WebhookUpdatedCheck(diffReport *diff.Diff, operationsSources *diff.Operatio
 	for _, deletedWebhook := range diffReport.WebhooksDiff.Deleted {
 		var baseSource *Source
 		if pathItem := diffReport.WebhooksDiff.Base[deletedWebhook]; pathItem != nil {
-			baseSource = sourceFromOrigin(pathItem.Origin)
+			baseSource = location.SourceFromOrigin(pathItem.Origin)
 		}
 		result = append(result, ComponentChange{
 			Id:        WebhookRemovedId,
diff --git a/checker/checker.go b/checker/checker.go
index 4157cfbc..4bb35dae 100644
--- a/checker/checker.go
+++ b/checker/checker.go
@@ -40,12 +40,9 @@ func CheckBackwardCompatibilityUntilLevel(config *Config, diffReport *diff.Diff,
 		result = append(result, errs...)
 	}
 
-	// A change a transition explains is reported by the transition instead, so
-	// it is dropped here and nothing downstream sees it.
-	result = slices.DeleteFunc(result, func(change Change) bool {
-		apiChange, ok := change.(ApiChange)
-		return ok && apiChange.claimed
-	})
+	// First, so a change a transition explains counts toward nothing below.
+	result = dropClaimed(result)
+	result = attachSharedSchemas(result)
 
 	// Runs before anything that reads a change's level.
 	result = capByGuards(config, result)
diff --git a/checker/checks_utils.go b/checker/checks_utils.go
index aef7259b..17e0bb32 100644
--- a/checker/checks_utils.go
+++ b/checker/checks_utils.go
@@ -16,14 +16,6 @@ func descriptionId(id string) string {
 	return id + "-description"
 }
 
-func propertyFullName(propertyPath string, propertyNames ...string) string {
-	propertyFullName := strings.Join(propertyNames, "/")
-	if propertyPath != "" {
-		propertyFullName = propertyPath + "/" + propertyFullName
-	}
-	return propertyFullName
-}
-
 func interfaceToString(arg any) string {
 	if arg == nil {
 		return "undefined"
diff --git a/checker/helpers_test.go b/checker/helpers_test.go
index 5566487f..aa1aba07 100644
--- a/checker/helpers_test.go
+++ b/checker/helpers_test.go
@@ -183,7 +183,7 @@ func requireApiChanges(t *testing.T, expected []checker.ApiChange, actual checke
 // normalizeApiChange clears fields that are not part of a change's test identity.
 func normalizeApiChange(c checker.ApiChange) checker.ApiChange {
 	c.Level = 0 // derived from the id via the rule registry, not part of test identity
-	return c
+	return c.WithoutSchemaDiffs()
 }
 
 // singleChange compares the two specs and asserts they produce exactly the one
diff --git a/checker/list_of_types_core.go b/checker/list_of_types_core.go
index 7cab667c..f72ba99f 100644
--- a/checker/list_of_types_core.go
+++ b/checker/list_of_types_core.go
@@ -4,13 +4,15 @@ import (
 	"strings"
 
 	"github.com/getkin/kin-openapi/openapi3"
+	"github.com/oasdiff/oasdiff/checker/location"
+	"github.com/oasdiff/oasdiff/checker/schemawalk"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
 // Core logic functions for ListOfTypes checking that can be reused by both full checkers and suppression functions
 
 // checkPropertyListOfTypesChange checks if a property change involves list-of-types patterns and returns breaking changes
-func checkPropertyListOfTypesChange(opInfo opInfo, propertyPath string, propertyName string, propertyDiff *diff.SchemaDiff,
+func checkPropertyListOfTypesChange(opInfo opInfo, root *diff.SchemaDiff, propertyPath string, propertyName string, propertyDiff *diff.SchemaDiff,
 	mediaType string, responseStatus string, isRequest bool) Changes {
 
 	result := make(Changes, 0)
@@ -29,28 +31,28 @@ func checkPropertyListOfTypesChange(opInfo opInfo, propertyPath string, property
 		// Request properties are contravariant: adding types = non-breaking, removing types = breaking
 		if len(listDiff.Deleted) > 0 {
 			messageId = RequestPropertyListOfTypesNarrowedId
-			args = []any{propertyFullName(propertyPath, propertyName), joinTypes(listDiff.Deleted), mediaType}
+			args = []any{schemawalk.PropertyFullName(propertyPath, propertyName), joinTypes(listDiff.Deleted), mediaType}
 		} else {
 			messageId = RequestPropertyListOfTypesWidenedId
-			args = []any{propertyFullName(propertyPath, propertyName), joinTypes(listDiff.Added), mediaType}
+			args = []any{schemawalk.PropertyFullName(propertyPath, propertyName), joinTypes(listDiff.Added), mediaType}
 		}
 	} else {
 		// Response properties are covariant: adding types = breaking, removing types = non-breaking
 		if len(listDiff.Added) > 0 {
 			messageId = ResponsePropertyListOfTypesWidenedId
-			args = []any{propertyFullName(propertyPath, propertyName), joinTypes(listDiff.Added), mediaType, responseStatus}
+			args = []any{schemawalk.PropertyFullName(propertyPath, propertyName), joinTypes(listDiff.Added), mediaType, responseStatus}
 		} else {
 			messageId = ResponsePropertyListOfTypesNarrowedId
-			args = []any{propertyFullName(propertyPath, propertyName), joinTypes(listDiff.Deleted), mediaType, responseStatus}
+			args = []any{schemawalk.PropertyFullName(propertyPath, propertyName), joinTypes(listDiff.Deleted), mediaType, responseStatus}
 		}
 	}
 
-	baseSource, revisionSource := SchemaFieldSources(opInfo.operationsSources, opInfo.methodDiff, propertyDiff, "type")
+	baseSource, revisionSource := location.SchemaFieldSources(opInfo.operationsSources, opInfo.methodDiff, propertyDiff, "type")
 	result = append(result, opInfo.NewApiChange(
 		messageId,
 		args,
 		"",
-	).WithSchema(propertyDiff).WithSources(baseSource, revisionSource))
+	).WithSchema(root, propertyDiff, schemawalk.PropertyFullName(propertyPath, propertyName)).WithSources(baseSource, revisionSource))
 
 	return result
 }
@@ -91,12 +93,12 @@ func checkBodyListOfTypesChange(opInfo opInfo, schemaDiff *diff.SchemaDiff, medi
 		}
 	}
 
-	baseSource, revisionSource := SchemaFieldSources(opInfo.operationsSources, opInfo.methodDiff, schemaDiff, "type")
+	baseSource, revisionSource := location.SchemaFieldSources(opInfo.operationsSources, opInfo.methodDiff, schemaDiff, "type")
 	result = append(result, opInfo.NewApiChange(
 		messageId,
 		args,
 		"",
-	).WithSchema(schemaDiff).WithSources(baseSource, revisionSource))
+	).WithSchema(schemaDiff, schemaDiff, "").WithSources(baseSource, revisionSource))
 
 	return result
 }
@@ -124,18 +126,18 @@ func checkParameterListOfTypesChange(opInfo opInfo, paramDiff *diff.ParameterDif
 		args = []any{param.In, param.Name, joinTypes(listDiff.Added)}
 	}
 
-	baseSource, revisionSource := SchemaFieldSources(opInfo.operationsSources, opInfo.methodDiff, paramDiff.SchemaDiff, "type")
+	baseSource, revisionSource := location.SchemaFieldSources(opInfo.operationsSources, opInfo.methodDiff, paramDiff.SchemaDiff, "type")
 	result = append(result, opInfo.NewApiChange(
 		messageId,
 		args,
 		"",
-	).WithSchema(paramDiff.SchemaDiff).WithSources(baseSource, revisionSource))
+	).WithSchema(paramDiff.SchemaDiff, paramDiff.SchemaDiff, "").WithSources(baseSource, revisionSource))
 
 	return result
 }
 
 // checkParameterPropertyListOfTypesChange checks if a parameter property change involves list-of-types patterns and returns breaking changes
-func checkParameterPropertyListOfTypesChange(opInfo opInfo, propertyPath string, propertyName string, propertyDiff *diff.SchemaDiff,
+func checkParameterPropertyListOfTypesChange(opInfo opInfo, root *diff.SchemaDiff, propertyPath string, propertyName string, propertyDiff *diff.SchemaDiff,
 	param *openapi3.Parameter) Changes {
 
 	result := make(Changes, 0)
@@ -152,18 +154,18 @@ func checkParameterPropertyListOfTypesChange(opInfo opInfo, propertyPath string,
 
 	if len(listDiff.Deleted) > 0 {
 		messageId = RequestParameterPropertyListOfTypesNarrowedId
-		args = []any{propertyFullName(propertyPath, propertyName), param.In, param.Name, joinTypes(listDiff.Deleted)}
+		args = []any{schemawalk.PropertyFullName(propertyPath, propertyName), param.In, param.Name, joinTypes(listDiff.Deleted)}
 	} else {
 		messageId = RequestParameterPropertyListOfTypesWidenedId
-		args = []any{propertyFullName(propertyPath, propertyName), param.In, param.Name, joinTypes(listDiff.Added)}
+		args = []any{schemawalk.PropertyFullName(propertyPath, propertyName), param.In, param.Name, joinTypes(listDiff.Added)}
 	}
 
-	baseSource, revisionSource := SchemaFieldSources(opInfo.operationsSources, opInfo.methodDiff, propertyDiff, "type")
+	baseSource, revisionSource := location.SchemaFieldSources(opInfo.operationsSources, opInfo.methodDiff, propertyDiff, "type")
 	result = append(result, opInfo.NewApiChange(
 		messageId,
 		args,
 		"",
-	).WithSchema(propertyDiff).WithSources(baseSource, revisionSource))
+	).WithSchema(root, propertyDiff, schemawalk.PropertyFullName(propertyPath, propertyName)).WithSources(baseSource, revisionSource))
 
 	return result
 }
diff --git a/checker/localizations/localizations.go b/checker/localizations/localizations.go
index fe20d10a..f127b31c 100644
--- a/checker/localizations/localizations.go
+++ b/checker/localizations/localizations.go
@@ -1,6 +1,6 @@
 // Code generated by go-localize; DO NOT EDIT.
 // This file was generated by robots at
-// 2026-09-09 12:56:45.681156 +0300 IDT m=+0.034681335
+// 2026-10-07 17:52:24.20729 +0300 IDT m=+0.033756835
 
 package localizations
 
@@ -1539,6 +1539,10 @@ var localizations = map[string]string{
 	"en.messages.response-write-only-property-became-required-description":            "response write-only property became required",
 	"en.messages.response-write-only-property-enum-value-added":                       "added the new %s enum value to the %s response write-only property for the response status %s",
 	"en.messages.response-write-only-property-enum-value-added-description":           "response write-only property enum value added",
+	"en.messages.shared-schema-detail-also":                                           "also at %s",
+	"en.messages.shared-schema-detail-also-cyclic":                                    "also at %s and more",
+	"en.messages.shared-schema-detail-also-more":                                      "also at %s and %d more",
+	"en.messages.shared-schema-detail-name":                                           "shared schema: %s",
 	"en.messages.sunset-deleted":                                                      "api sunset date deleted, but deprecated=true kept",
 	"en.messages.sunset-deleted-description":                                          "sunset deleted",
 	"en.messages.total-changes":                                                       "%d changes: %d %s, %d %s, %d %s\n",
@@ -3077,6 +3081,10 @@ var localizations = map[string]string{
 	"es.messages.response-write-only-property-became-required-description":            "propiedad de solo escritura de respuesta se volvió requerida",
 	"es.messages.response-write-only-property-enum-value-added":                       "agregado el nuevo valor enum %s a la propiedad de solo escritura %s para el estado %s",
 	"es.messages.response-write-only-property-enum-value-added-description":           "valor del enum de la propiedad de solo escritura de respuesta agregado",
+	"es.messages.shared-schema-detail-also":                                           "también en %s",
+	"es.messages.shared-schema-detail-also-cyclic":                                    "también en %s y más",
+	"es.messages.shared-schema-detail-also-more":                                      "también en %s y %d más",
+	"es.messages.shared-schema-detail-name":                                           "esquema compartido: %s",
 	"es.messages.sunset-deleted":                                                      "fecha de expiración de api eliminada, pero deprecated=true mantenido",
 	"es.messages.sunset-deleted-description":                                          "fecha de expiración removida",
 	"es.messages.total-changes":                                                       "%d cambios: %d %s, %d %s, %d %s\n",
@@ -4615,6 +4623,10 @@ var localizations = map[string]string{
 	"pt-br.messages.response-write-only-property-became-required-description":            "propriedade somente escrita da resposta tornou-se obrigatória",
 	"pt-br.messages.response-write-only-property-enum-value-added":                       "o novo valor %s do enum foi adicionado à propriedade somente escrita %s para o status %s",
 	"pt-br.messages.response-write-only-property-enum-value-added-description":           "valor do enum da propriedade somente escrita da resposta adicionado",
+	"pt-br.messages.shared-schema-detail-also":                                           "também em %s",
+	"pt-br.messages.shared-schema-detail-also-cyclic":                                    "também em %s e mais",
+	"pt-br.messages.shared-schema-detail-also-more":                                      "também em %s e mais %d",
+	"pt-br.messages.shared-schema-detail-name":                                           "schema compartilhado: %s",
 	"pt-br.messages.sunset-deleted":                                                      "data de expiração da api excluída, mas deprecated=true mantido",
 	"pt-br.messages.sunset-deleted-description":                                          "data de expiração removida",
 	"pt-br.messages.total-changes":                                                       "%d alterações: %d %s, %d %s, %d %s\n",
@@ -6155,6 +6167,10 @@ var localizations = map[string]string{
 	"ru.messages.response-write-only-property-became-required-description":            "свойство ответа только для записи стало обязательным",
 	"ru.messages.response-write-only-property-enum-value-added":                       "добавлено значение enum %s для свойства только для записи %s в ответе со статусом %s",
 	"ru.messages.response-write-only-property-enum-value-added-description":           "добавлено enum значение свойства ответа только для записи",
+	"ru.messages.shared-schema-detail-also":                                           "также в %s",
+	"ru.messages.shared-schema-detail-also-cyclic":                                    "также в %s и других",
+	"ru.messages.shared-schema-detail-also-more":                                      "также в %s и ещё %d",
+	"ru.messages.shared-schema-detail-name":                                           "общая схема: %s",
 	"ru.messages.sunset-deleted":                                                      "удалена дата sunset date у API, но сохранён deprecated=true",
 	"ru.messages.sunset-deleted-description":                                          "дата прекращения действия удалена",
 	"ru.messages.total-changes":                                                       "%d изменений: %d %s, %d %s, %d %s\n",
diff --git a/checker/localizations_src/en/messages.yaml b/checker/localizations_src/en/messages.yaml
index dc244c63..287c2f58 100644
--- a/checker/localizations_src/en/messages.yaml
+++ b/checker/localizations_src/en/messages.yaml
@@ -1559,3 +1559,7 @@ response-property-min-unset: the %s response property's min was unset from %s fo
 response-property-min-unset-description: response property min unset
 response-property-multiple-of-set: the %s response property's multipleOf was set to %s for the response status %s
 response-property-multiple-of-set-description: response property multipleOf set
+shared-schema-detail-also: "also at %s"
+shared-schema-detail-also-cyclic: "also at %s and more"
+shared-schema-detail-also-more: "also at %s and %d more"
+shared-schema-detail-name: "shared schema: %s"
diff --git a/checker/localizations_src/es/messages.yaml b/checker/localizations_src/es/messages.yaml
index b4c7204f..b5defd49 100644
--- a/checker/localizations_src/es/messages.yaml
+++ b/checker/localizations_src/es/messages.yaml
@@ -1548,3 +1548,7 @@ response-property-min-unset: el valor min de la propiedad de respuesta %s fue re
 response-property-min-unset-description: valor min de la propiedad de respuesta removido
 response-property-multiple-of-set: el valor multipleOf de la propiedad de respuesta %s fue establecido en %s para el estado %s
 response-property-multiple-of-set-description: valor multipleOf de la propiedad de respuesta establecido
+shared-schema-detail-also: "también en %s"
+shared-schema-detail-also-cyclic: "también en %s y más"
+shared-schema-detail-also-more: "también en %s y %d más"
+shared-schema-detail-name: "esquema compartido: %s"
diff --git a/checker/localizations_src/pt-br/messages.yaml b/checker/localizations_src/pt-br/messages.yaml
index b90e8717..fdfcc07d 100644
--- a/checker/localizations_src/pt-br/messages.yaml
+++ b/checker/localizations_src/pt-br/messages.yaml
@@ -1549,3 +1549,7 @@ response-property-min-unset: o valor min da propriedade de resposta %s foi remov
 response-property-min-unset-description: valor min da propriedade de resposta removido
 response-property-multiple-of-set: o valor multipleOf da propriedade de resposta %s foi definido como %s para o status %s
 response-property-multiple-of-set-description: valor multipleOf da propriedade de resposta definido
+shared-schema-detail-also: "também em %s"
+shared-schema-detail-also-cyclic: "também em %s e mais"
+shared-schema-detail-also-more: "também em %s e mais %d"
+shared-schema-detail-name: "schema compartilhado: %s"
diff --git a/checker/localizations_src/ru/messages.yaml b/checker/localizations_src/ru/messages.yaml
index afe7c161..55f9c33c 100644
--- a/checker/localizations_src/ru/messages.yaml
+++ b/checker/localizations_src/ru/messages.yaml
@@ -1551,3 +1551,7 @@ response-property-min-unset: значение min у поля ответа %s у
 response-property-min-unset-description: удалено значение min поля ответа
 response-property-multiple-of-set: у поля ответа %s задано значение multipleOf в %s, для ответа со статусом %s
 response-property-multiple-of-set-description: установлено значение multipleOf поля ответа
+shared-schema-detail-also: "также в %s"
+shared-schema-detail-also-cyclic: "также в %s и других"
+shared-schema-detail-also-more: "также в %s и ещё %d"
+shared-schema-detail-name: "общая схема: %s"
diff --git a/checker/location/doc.go b/checker/location/doc.go
new file mode 100644
index 00000000..7315c768
--- /dev/null
+++ b/checker/location/doc.go
@@ -0,0 +1,4 @@
+// Package location finds where a change is in a spec: the file, line and
+// column of the operation, parameter, response, schema or field it concerns,
+// on the base side and the revision side.
+package location
diff --git a/checker/source.go b/checker/location/source.go
similarity index 87%
rename from checker/source.go
rename to checker/location/source.go
index 0a45b258..d4981c82 100644
--- a/checker/source.go
+++ b/checker/location/source.go
@@ -1,4 +1,4 @@
-package checker
+package location
 
 import (
 	"github.com/getkin/kin-openapi/openapi3"
@@ -130,9 +130,9 @@ func NewSourceFromSequenceItem(operationsSources *diff.OperationsSourcesMap, ope
 	return nil
 }
 
-// sequenceItemSource is NewSourceFromSequenceItem with a fallback: the item's
+// SequenceItemSource is NewSourceFromSequenceItem with a fallback: the item's
 // location, or fallback when op or the item's origin is missing.
-func sequenceItemSource(operationsSources *diff.OperationsSourcesMap, op *openapi3.Operation, field, value string, fallback *Source) *Source {
+func SequenceItemSource(operationsSources *diff.OperationsSourcesMap, op *openapi3.Operation, field, value string, fallback *Source) *Source {
 	if op != nil {
 		if s := NewSourceFromSequenceItem(operationsSources, op, op.Origin, field, value); s != nil {
 			return s
@@ -141,9 +141,9 @@ func sequenceItemSource(operationsSources *diff.OperationsSourcesMap, op *openap
 	return fallback
 }
 
-// operationFieldSources returns source locations from a specific field within operation Origins.
+// OperationFieldSources returns source locations from a specific field within operation Origins.
 // Falls back to operation-level sources when the field is not found in origin data.
-func operationFieldSources(operationsSources *diff.OperationsSourcesMap, operationItem *diff.MethodDiff, field string) (*Source, *Source) {
+func OperationFieldSources(operationsSources *diff.OperationsSourcesMap, operationItem *diff.MethodDiff, field string) (*Source, *Source) {
 	hasOrigin := (operationItem.Base != nil && operationItem.Base.Origin != nil) ||
 		(operationItem.Revision != nil && operationItem.Revision.Origin != nil)
 	if !hasOrigin {
@@ -160,9 +160,9 @@ func operationFieldSources(operationsSources *diff.OperationsSourcesMap, operati
 	return baseSource, revisionSource
 }
 
-// parameterFieldSources returns source locations from a specific field within parameter Origins.
+// ParameterFieldSources returns source locations from a specific field within parameter Origins.
 // Falls back to parameter-level sources when the field is not found in origin data.
-func parameterFieldSources(operationsSources *diff.OperationsSourcesMap, operationItem *diff.MethodDiff, paramDiff *diff.ParameterDiff, field string) (*Source, *Source) {
+func ParameterFieldSources(operationsSources *diff.OperationsSourcesMap, operationItem *diff.MethodDiff, paramDiff *diff.ParameterDiff, field string) (*Source, *Source) {
 	if paramDiff == nil {
 		return operationSources(operationsSources, operationItem.Base, operationItem.Revision)
 	}
@@ -295,10 +295,10 @@ func SchemaAddedItemSources(operationsSources *diff.OperationsSourcesMap, operat
 	return nil, revisionSource
 }
 
-// schemaMapItemSource returns the source location for a named schema within a Schemas map
+// SchemaMapItemSource returns the source location for a named schema within a Schemas map
 // (e.g., a specific key in dependentSchemas, patternProperties, or properties).
 // It uses the schema's own Origin rather than the parent field's origin.
-func schemaMapItemSource(operationsSources *diff.OperationsSourcesMap, operation *openapi3.Operation, schemas openapi3.Schemas, name string) *Source {
+func SchemaMapItemSource(operationsSources *diff.OperationsSourcesMap, operation *openapi3.Operation, schemas openapi3.Schemas, name string) *Source {
 	if schemas == nil {
 		return nil
 	}
@@ -378,17 +378,17 @@ func subschemaSource(operationsSources *diff.OperationsSourcesMap, operation *op
 	}
 }
 
-// parameterSource returns the source location of a specific parameter.
+// ParameterSource returns the source location of a specific parameter.
 // Returns nil when the parameter has no origin data.
-func parameterSource(operationsSources *diff.OperationsSourcesMap, op *openapi3.Operation, param *openapi3.Parameter) *Source {
+func ParameterSource(operationsSources *diff.OperationsSourcesMap, op *openapi3.Operation, param *openapi3.Parameter) *Source {
 	if op == nil || param == nil || param.Origin == nil {
 		return nil
 	}
 	return NewSourceFromOrigin(operationsSources, op, param.Origin)
 }
 
-// requestBodyFieldSources returns source locations from a specific field within request body Origins.
-func requestBodyFieldSources(operationsSources *diff.OperationsSourcesMap, operationItem *diff.MethodDiff, field string) (*Source, *Source) {
+// RequestBodyFieldSources returns source locations from a specific field within request body Origins.
+func RequestBodyFieldSources(operationsSources *diff.OperationsSourcesMap, operationItem *diff.MethodDiff, field string) (*Source, *Source) {
 	var baseOrigin, revisionOrigin *openapi3.Origin
 	if operationItem.Base != nil && operationItem.Base.RequestBody != nil && operationItem.Base.RequestBody.Value != nil {
 		baseOrigin = operationItem.Base.RequestBody.Value.Origin
@@ -411,18 +411,18 @@ func requestBodyFieldSources(operationsSources *diff.OperationsSourcesMap, opera
 	return baseSource, revisionSource
 }
 
-// requestBodySource returns the source location of the request body of an operation.
+// RequestBodySource returns the source location of the request body of an operation.
 // Returns nil when the request body has no origin data.
-func requestBodySource(operationsSources *diff.OperationsSourcesMap, op *openapi3.Operation) *Source {
+func RequestBodySource(operationsSources *diff.OperationsSourcesMap, op *openapi3.Operation) *Source {
 	if op == nil || op.RequestBody == nil || op.RequestBody.Value == nil || op.RequestBody.Value.Origin == nil {
 		return nil
 	}
 	return NewSourceFromOrigin(operationsSources, op, op.RequestBody.Value.Origin)
 }
 
-// requestBodyMediaTypeSource returns the source location of a specific media type within a request body.
+// RequestBodyMediaTypeSource returns the source location of a specific media type within a request body.
 // Returns nil when the media type has no origin data.
-func requestBodyMediaTypeSource(operationsSources *diff.OperationsSourcesMap, op *openapi3.Operation, mediaType string) *Source {
+func RequestBodyMediaTypeSource(operationsSources *diff.OperationsSourcesMap, op *openapi3.Operation, mediaType string) *Source {
 	if op == nil || op.RequestBody == nil || op.RequestBody.Value == nil || op.RequestBody.Value.Content == nil {
 		return nil
 	}
@@ -432,9 +432,9 @@ func requestBodyMediaTypeSource(operationsSources *diff.OperationsSourcesMap, op
 	return nil
 }
 
-// mediaTypeSource returns the source location of a specific media type within a response.
+// MediaTypeSource returns the source location of a specific media type within a response.
 // Returns nil when the media type has no origin data.
-func mediaTypeSource(operationsSources *diff.OperationsSourcesMap, op *openapi3.Operation, response *openapi3.Response, mediaType string) *Source {
+func MediaTypeSource(operationsSources *diff.OperationsSourcesMap, op *openapi3.Operation, response *openapi3.Response, mediaType string) *Source {
 	if op == nil || response == nil || response.Content == nil {
 		return nil
 	}
@@ -444,21 +444,21 @@ func mediaTypeSource(operationsSources *diff.OperationsSourcesMap, op *openapi3.
 	return nil
 }
 
-// responseMediaTypeNameSources returns source locations for a renamed media type within a response.
+// ResponseMediaTypeNameSources returns source locations for a renamed media type within a response.
 // It points to the old media-type line in the base and the new media-type line in the revision.
 // Falls back to response-level sources when media type origin data is unavailable.
-func responseMediaTypeNameSources(operationsSources *diff.OperationsSourcesMap, operationItem *diff.MethodDiff, responseDiff *diff.ResponseDiff, fromMediaType, toMediaType string) (*Source, *Source) {
-	baseSource := mediaTypeSource(operationsSources, operationItem.Base, responseDiff.Base, fromMediaType)
-	revisionSource := mediaTypeSource(operationsSources, operationItem.Revision, responseDiff.Revision, toMediaType)
+func ResponseMediaTypeNameSources(operationsSources *diff.OperationsSourcesMap, operationItem *diff.MethodDiff, responseDiff *diff.ResponseDiff, fromMediaType, toMediaType string) (*Source, *Source) {
+	baseSource := MediaTypeSource(operationsSources, operationItem.Base, responseDiff.Base, fromMediaType)
+	revisionSource := MediaTypeSource(operationsSources, operationItem.Revision, responseDiff.Revision, toMediaType)
 	if baseSource == nil && revisionSource == nil {
 		return ResponseSources(operationsSources, operationItem, responseDiff)
 	}
 	return baseSource, revisionSource
 }
 
-// headerSources returns source locations from the base and revision headers within a response.
+// HeaderSources returns source locations from the base and revision headers within a response.
 // Falls back to response-level sources when header origin data is unavailable.
-func headerSources(operationsSources *diff.OperationsSourcesMap, operationItem *diff.MethodDiff, responseDiff *diff.ResponseDiff, headerName string) (*Source, *Source) {
+func HeaderSources(operationsSources *diff.OperationsSourcesMap, operationItem *diff.MethodDiff, responseDiff *diff.ResponseDiff, headerName string) (*Source, *Source) {
 	var baseOrigin, revisionOrigin *openapi3.Origin
 	if responseDiff.Base != nil {
 		if h := responseDiff.Base.Headers[headerName]; h != nil && h.Value != nil {
@@ -486,18 +486,18 @@ func headerSources(operationsSources *diff.OperationsSourcesMap, operationItem *
 	return baseSource, revisionSource
 }
 
-// propertySource returns the source location of a specific property schema.
+// PropertySource returns the source location of a specific property schema.
 // Returns nil when the schema has no origin data.
-func propertySource(operationsSources *diff.OperationsSourcesMap, op *openapi3.Operation, schema *openapi3.Schema) *Source {
+func PropertySource(operationsSources *diff.OperationsSourcesMap, op *openapi3.Operation, schema *openapi3.Schema) *Source {
 	if op == nil || schema == nil || schema.Origin == nil {
 		return nil
 	}
 	return NewSourceFromOrigin(operationsSources, op, schema.Origin)
 }
 
-// sourceFromOrigin creates a Source directly from an Origin.
+// SourceFromOrigin creates a Source directly from an Origin.
 // Used for component-level changes where no operation context is available.
-func sourceFromOrigin(origin *openapi3.Origin) *Source {
+func SourceFromOrigin(origin *openapi3.Origin) *Source {
 	if origin == nil || origin.Key == nil {
 		return nil
 	}
@@ -510,10 +510,10 @@ func sourceFromOrigin(origin *openapi3.Origin) *Source {
 	}
 }
 
-// securitySource returns the location of an operation's "security" field,
+// SecuritySource returns the location of an operation's "security" field,
 // falling back to the operation's own location. Returns nil when the operation
 // has no origin data.
-func securitySource(operationsSources *diff.OperationsSourcesMap, op *openapi3.Operation) *Source {
+func SecuritySource(operationsSources *diff.OperationsSourcesMap, op *openapi3.Operation) *Source {
 	if op == nil || op.Origin == nil {
 		return nil
 	}
@@ -523,10 +523,10 @@ func securitySource(operationsSources *diff.OperationsSourcesMap, op *openapi3.O
 	return NewSourceFromOrigin(operationsSources, op, op.Origin)
 }
 
-// sourceFromField creates a Source from a named field of an origin (e.g. the
+// SourceFromField creates a Source from a named field of an origin (e.g. the
 // document-root "security" field). Used for top-level changes where no
 // operation context is available. Returns nil when the field has no origin data.
-func sourceFromField(origin *openapi3.Origin, field string) *Source {
+func SourceFromField(origin *openapi3.Origin, field string) *Source {
 	if origin == nil {
 		return nil
 	}
@@ -540,12 +540,12 @@ func sourceFromField(origin *openapi3.Origin, field string) *Source {
 	return nil
 }
 
-// stabilityFieldSource returns the location of the x-stability-level field on
+// StabilityFieldSource returns the location of the x-stability-level field on
 // the element whose origin is given (an operation or a property schema),
 // falling back to the element's own location. op supplies the file for the
 // fallback when the field location carries none. Returns nil without origin
 // data.
-func stabilityFieldSource(operationsSources *diff.OperationsSourcesMap, op *openapi3.Operation, origin *openapi3.Origin) *Source {
+func StabilityFieldSource(operationsSources *diff.OperationsSourcesMap, op *openapi3.Operation, origin *openapi3.Origin) *Source {
 	if origin == nil {
 		return nil
 	}
@@ -558,3 +558,25 @@ func stabilityFieldSource(operationsSources *diff.OperationsSourcesMap, op *open
 func NewEmptySource() *Source {
 	return nil
 }
+
+// ResponseSource returns a Source for a specific response status code within an operation.
+// Falls back to the "responses" field location if the specific status has no origin data.
+func ResponseSource(operationsSources *diff.OperationsSourcesMap, op *openapi3.Operation, responseStatus string) *Source {
+	if op == nil {
+		return nil
+	}
+
+	if op.Responses != nil {
+		if responseRef := op.Responses.Value(responseStatus); responseRef != nil {
+			if responseRef.Value != nil && responseRef.Value.Origin != nil {
+				return NewSourceFromOrigin(operationsSources, op, responseRef.Value.Origin)
+			}
+		}
+	}
+
+	// Fall back to "responses" field within the operation
+	if op.Origin == nil {
+		return nil
+	}
+	return NewSourceFromField(operationsSources, op, op.Origin, "responses")
+}
diff --git a/checker/source_test.go b/checker/location/source_test.go
similarity index 83%
rename from checker/source_test.go
rename to checker/location/source_test.go
index eeb1e598..3838a75b 100644
--- a/checker/source_test.go
+++ b/checker/location/source_test.go
@@ -1,62 +1,14 @@
-package checker_test
+package location_test
 
 import (
 	"testing"
 
 	"github.com/getkin/kin-openapi/openapi3"
-	"github.com/oasdiff/oasdiff/checker"
+	"github.com/oasdiff/oasdiff/checker/location"
 	"github.com/oasdiff/oasdiff/diff"
-	"github.com/oasdiff/oasdiff/load"
 	"github.com/stretchr/testify/require"
 )
 
-func TestApiChange_SourceFile(t *testing.T) {
-	apiChangeSourceFile := apiChange
-	apiChangeSourceFile.SourceFile = ""
-	apiChangeSourceFile.Source = load.NewSource("spec.yaml")
-
-	require.Equal(t, "spec.yaml", apiChangeSourceFile.GetSourceFile())
-}
-
-func TestApiChange_SourceUrl(t *testing.T) {
-	apiChangeSourceFile := apiChange
-	apiChangeSourceFile.SourceFile = ""
-	apiChangeSourceFile.Source = load.NewSource("http://google.com/spec.yaml")
-
-	require.Equal(t, "", apiChangeSourceFile.GetSourceFile())
-}
-
-func TestApiChangeWithSources_DirectConstruction(t *testing.T) {
-	// Test direct construction of ApiChange with BaseSource and RevisionSource
-	baseSource := checker.NewSource("base.yaml", 10, 5)
-	revisionSource := checker.NewSource("revision.yaml", 12, 7)
-
-	change := checker.ApiChange{
-		Id:        "test-id",
-		Args:      []any{"arg1"},
-		Comment:   "test comment",
-		Level:     checker.INFO,
-		Operation: "GET",
-		Path:      "/test",
-		CommonChange: checker.CommonChange{
-			BaseSource:     baseSource,
-			RevisionSource: revisionSource,
-		},
-	}
-
-	// Test that the new fields are set correctly
-	require.Equal(t, baseSource, change.GetBaseSource())
-	require.Equal(t, revisionSource, change.GetRevisionSource())
-	require.NotEmpty(t, change.GetBaseSource())
-	require.NotEmpty(t, change.GetRevisionSource())
-	require.Equal(t, "base.yaml", change.GetBaseSource().File)
-	require.Equal(t, 10, change.GetBaseSource().Line)
-	require.Equal(t, 5, change.GetBaseSource().Column)
-	require.Equal(t, "revision.yaml", change.GetRevisionSource().File)
-	require.Equal(t, 12, change.GetRevisionSource().Line)
-	require.Equal(t, 7, change.GetRevisionSource().Column)
-}
-
 func TestSchemaSources(t *testing.T) {
 	baseOp := &openapi3.Operation{}
 	revisionOp := &openapi3.Operation{
@@ -80,7 +32,7 @@ func TestSchemaSources(t *testing.T) {
 
 	schemaDiff := &diff.SchemaDiff{Base: baseSchema, Revision: revisionSchema}
 
-	baseSource, revisionSource := checker.SchemaSources(&sources, operationItem, schemaDiff)
+	baseSource, revisionSource := location.SchemaSources(&sources, operationItem, schemaDiff)
 	require.Equal(t, "base.yaml", baseSource.File)
 	require.Equal(t, 10, baseSource.Line)
 	require.Equal(t, 5, baseSource.Column)
@@ -106,7 +58,7 @@ func TestSchemaSources_NoOrigin_FallsBackToOperation(t *testing.T) {
 	// Schema without origin data
 	schemaDiff := &diff.SchemaDiff{Base: &openapi3.Schema{}, Revision: &openapi3.Schema{}}
 
-	baseSource, revisionSource := checker.SchemaSources(&sources, operationItem, schemaDiff)
+	baseSource, revisionSource := location.SchemaSources(&sources, operationItem, schemaDiff)
 	require.Equal(t, "base.yaml", baseSource.File)
 	require.Equal(t, 3, baseSource.Line)
 	require.Equal(t, "revision.yaml", revisionSource.File)
@@ -127,7 +79,7 @@ func TestSchemaSources_NilDiff_FallsBackToOperation(t *testing.T) {
 	sources := diff.OperationsSourcesMap{baseOp: "base.yaml", revisionOp: "revision.yaml"}
 	operationItem := &diff.MethodDiff{Base: baseOp, Revision: revisionOp}
 
-	baseSource, revisionSource := checker.SchemaSources(&sources, operationItem, nil)
+	baseSource, revisionSource := location.SchemaSources(&sources, operationItem, nil)
 	require.Equal(t, "base.yaml", baseSource.File)
 	require.Equal(t, 3, baseSource.Line)
 	require.Equal(t, "revision.yaml", revisionSource.File)
@@ -157,7 +109,7 @@ func TestParameterSources(t *testing.T) {
 
 	paramDiff := &diff.ParameterDiff{Base: baseParam, Revision: revisionParam}
 
-	baseSource, revisionSource := checker.ParameterSources(&sources, operationItem, paramDiff)
+	baseSource, revisionSource := location.ParameterSources(&sources, operationItem, paramDiff)
 	require.Equal(t, "base.yaml", baseSource.File)
 	require.Equal(t, 20, baseSource.Line)
 	require.Equal(t, 9, baseSource.Column)
@@ -188,7 +140,7 @@ func TestResponseSources(t *testing.T) {
 
 	respDiff := &diff.ResponseDiff{Base: baseResp, Revision: revisionResp}
 
-	baseSource, revisionSource := checker.ResponseSources(&sources, operationItem, respDiff)
+	baseSource, revisionSource := location.ResponseSources(&sources, operationItem, respDiff)
 	require.Equal(t, "base.yaml", baseSource.File)
 	require.Equal(t, 30, baseSource.Line)
 	require.Equal(t, 7, baseSource.Column)
@@ -222,7 +174,7 @@ func TestSchemaFieldSources(t *testing.T) {
 	schemaDiff := &diff.SchemaDiff{Base: baseSchema, Revision: revisionSchema}
 
 	// Field-level precision
-	baseSource, revisionSource := checker.SchemaFieldSources(&sources, operationItem, schemaDiff, "type")
+	baseSource, revisionSource := location.SchemaFieldSources(&sources, operationItem, schemaDiff, "type")
 	require.Equal(t, "base.yaml", baseSource.File)
 	require.Equal(t, 11, baseSource.Line)
 	require.Equal(t, 7, baseSource.Column)
@@ -231,7 +183,7 @@ func TestSchemaFieldSources(t *testing.T) {
 	require.Equal(t, 7, revisionSource.Column)
 
 	// Missing field returns nil (field doesn't exist in YAML)
-	baseSource, revisionSource = checker.SchemaFieldSources(&sources, operationItem, schemaDiff, "format")
+	baseSource, revisionSource = location.SchemaFieldSources(&sources, operationItem, schemaDiff, "format")
 	require.Nil(t, baseSource)
 	require.Nil(t, revisionSource)
 }
@@ -243,7 +195,7 @@ func TestNewSourceFromOrigin_StripsGitRevisionPrefix(t *testing.T) {
 		Key: &openapi3.Location{File: "HEAD:openapi.yaml", Line: 10, Column: 5},
 	}
 
-	source := checker.NewSourceFromOrigin(&sources, op, origin)
+	source := location.NewSourceFromOrigin(&sources, op, origin)
 	require.Equal(t, "openapi.yaml", source.File)
 	require.Equal(t, 10, source.Line)
 	require.Equal(t, 5, source.Column)
@@ -259,7 +211,7 @@ func TestNewSourceFromField_StripsGitRevisionPrefix(t *testing.T) {
 		},
 	}
 
-	source := checker.NewSourceFromField(&sources, op, origin, "pattern")
+	source := location.NewSourceFromField(&sources, op, origin, "pattern")
 	require.Equal(t, "openapi.yaml", source.File)
 	require.Equal(t, 15, source.Line)
 	require.Equal(t, 14, source.Column)
@@ -274,7 +226,7 @@ func TestNewSourceFromSequenceItem_StripsGitRevisionPrefix(t *testing.T) {
 		},
 	}
 
-	source := checker.NewSourceFromSequenceItem(&sources, op, origin, "type", "string")
+	source := location.NewSourceFromSequenceItem(&sources, op, origin, "type", "string")
 	require.Equal(t, "openapi.yaml", source.File)
 	require.Equal(t, 4, source.Line)
 	require.Equal(t, 11, source.Column)
@@ -312,7 +264,7 @@ func TestSubschemaSources_AllOf_Added_Inline(t *testing.T) {
 	schemaDiff := &diff.SchemaDiff{Base: baseSchema, Revision: revisionSchema}
 
 	// Added inline subschema at revision index 2 (baseIndex=-1)
-	baseSource, revisionSource := checker.SubschemaSources(&sources, operationItem, schemaDiff, "allOf", -1, 2)
+	baseSource, revisionSource := location.SubschemaSources(&sources, operationItem, schemaDiff, "allOf", -1, 2)
 	require.Nil(t, baseSource)
 	require.NotNil(t, revisionSource)
 	require.Equal(t, "revision.yaml", revisionSource.File)
@@ -373,7 +325,7 @@ func TestSubschemaSources_AllOf_Added_Ref(t *testing.T) {
 	schemaDiff := &diff.SchemaDiff{Base: baseSchema, Revision: revisionSchema}
 
 	// Added $ref subschema at revision index 2: should point to line 17 ($ref line), NOT line 66 (component def)
-	baseSource, revisionSource := checker.SubschemaSources(&sources, operationItem, schemaDiff, "allOf", -1, 2)
+	baseSource, revisionSource := location.SubschemaSources(&sources, operationItem, schemaDiff, "allOf", -1, 2)
 	require.Nil(t, baseSource)
 	require.NotNil(t, revisionSource)
 	require.Equal(t, "revision.yaml", revisionSource.File)
@@ -413,7 +365,7 @@ func TestSubschemaSources_OneOf_Deleted(t *testing.T) {
 	schemaDiff := &diff.SchemaDiff{Base: baseSchema, Revision: revisionSchema}
 
 	// Deleted subschema at base index 2 (revisionIndex=-1)
-	baseSource, revisionSource := checker.SubschemaSources(&sources, operationItem, schemaDiff, "oneOf", 2, -1)
+	baseSource, revisionSource := location.SubschemaSources(&sources, operationItem, schemaDiff, "oneOf", 2, -1)
 	require.NotNil(t, baseSource)
 	require.Nil(t, revisionSource)
 	require.Equal(t, "base.yaml", baseSource.File)
@@ -451,7 +403,7 @@ func TestSubschemaSources_AnyOf_NoOrigin_FallsBack(t *testing.T) {
 	schemaDiff := &diff.SchemaDiff{Base: baseSchema, Revision: revisionSchema}
 
 	// Subschema has no origin → falls back to field-level source
-	baseSource, revisionSource := checker.SubschemaSources(&sources, operationItem, schemaDiff, "anyOf", -1, 1)
+	baseSource, revisionSource := location.SubschemaSources(&sources, operationItem, schemaDiff, "anyOf", -1, 1)
 	// Fallback to field-level: both base and revision should have anyOf field source
 	require.NotNil(t, baseSource)
 	require.Equal(t, 10, baseSource.Line) // anyOf field line, not schema key line
@@ -470,7 +422,7 @@ func TestSubschemaSources_NilSchemaDiff(t *testing.T) {
 	operationItem := &diff.MethodDiff{Base: baseOp, Revision: revisionOp}
 
 	// Nil schemaDiff falls back to operation sources
-	baseSource, revisionSource := checker.SubschemaSources(&sources, operationItem, nil, "allOf", -1, 0)
+	baseSource, revisionSource := location.SubschemaSources(&sources, operationItem, nil, "allOf", -1, 0)
 	require.Equal(t, "base.yaml", baseSource.File)
 	require.Equal(t, 3, baseSource.Line)
 	require.Equal(t, "revision.yaml", revisionSource.File)
@@ -500,7 +452,7 @@ func TestSubschemaSources_InvalidField(t *testing.T) {
 	schemaDiff := &diff.SchemaDiff{Base: baseSchema, Revision: revisionSchema}
 
 	// Invalid field name returns nil from subschemaSource, falls back to field-level (also nil for invalid field)
-	baseSource, revisionSource := checker.SubschemaSources(&sources, operationItem, schemaDiff, "invalid", -1, 0)
+	baseSource, revisionSource := location.SubschemaSources(&sources, operationItem, schemaDiff, "invalid", -1, 0)
 	require.Nil(t, baseSource)
 	require.Nil(t, revisionSource)
 }
@@ -530,7 +482,7 @@ func TestSubschemaSources_IndexOutOfRange(t *testing.T) {
 	schemaDiff := &diff.SchemaDiff{Base: baseSchema, Revision: revisionSchema}
 
 	// Index 99 is out of range → falls back to field-level source
-	baseSource, revisionSource := checker.SubschemaSources(&sources, operationItem, schemaDiff, "allOf", -1, 99)
+	baseSource, revisionSource := location.SubschemaSources(&sources, operationItem, schemaDiff, "allOf", -1, 99)
 	require.NotNil(t, baseSource)
 	require.Equal(t, 14, baseSource.Line)
 	require.NotNil(t, revisionSource)
@@ -552,24 +504,24 @@ func TestNewSourceFromSequenceItem(t *testing.T) {
 	}
 
 	// Lookup existing item
-	source := checker.NewSourceFromSequenceItem(&sources, op, origin, "type", "null")
+	source := location.NewSourceFromSequenceItem(&sources, op, origin, "type", "null")
 	require.Equal(t, "spec.yaml", source.File)
 	require.Equal(t, 5, source.Line)
 	require.Equal(t, 11, source.Column)
 
 	// Lookup first item
-	source = checker.NewSourceFromSequenceItem(&sources, op, origin, "type", "string")
+	source = location.NewSourceFromSequenceItem(&sources, op, origin, "type", "string")
 	require.Equal(t, 4, source.Line)
 
 	// Lookup missing item returns nil
-	source = checker.NewSourceFromSequenceItem(&sources, op, origin, "type", "boolean")
+	source = location.NewSourceFromSequenceItem(&sources, op, origin, "type", "boolean")
 	require.Nil(t, source)
 
 	// Lookup missing field returns nil
-	source = checker.NewSourceFromSequenceItem(&sources, op, origin, "enum", "foo")
+	source = location.NewSourceFromSequenceItem(&sources, op, origin, "enum", "foo")
 	require.Nil(t, source)
 
 	// Nil origin returns nil
-	source = checker.NewSourceFromSequenceItem(&sources, op, nil, "type", "string")
+	source = location.NewSourceFromSequenceItem(&sources, op, nil, "type", "string")
 	require.Nil(t, source)
 }
diff --git a/checker/media_type_walker.go b/checker/media_type_walker.go
index dc7fdecb..0d7f8036 100644
--- a/checker/media_type_walker.go
+++ b/checker/media_type_walker.go
@@ -3,6 +3,7 @@ package checker
 import (
 	"github.com/getkin/kin-openapi/openapi3"
 
+	"github.com/oasdiff/oasdiff/checker/schemawalk"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -39,7 +40,7 @@ func (info mediaTypeInfo) newChange(id string, args []any, comment string) ApiCh
 		info.operationItem.Revision,
 		info.method,
 		info.path,
-	).WithSchema(info.schemaDiff).WithDetails(info.mediaTypeDetails).
+	).WithSchema(info.schemaDiff, info.schemaDiff, "").WithDetails(info.mediaTypeDetails).
 		WithDisclaimers(allOfDisclaimers(false, info.schemaDiff))
 }
 
@@ -62,13 +63,12 @@ func schemaHasAllOf(schema *openapi3.Schema) bool {
 }
 
 // walkProperties invokes processor for every modified property under
-// info.schemaDiff. The recursion is checkModifiedPropertiesDiff's, so sub-schema
-// coverage stays whatever that primitive does.
+// info.schemaDiff that schemawalk.Walker reaches.
 func (info mediaTypeInfo) walkProperties(processor func(p propertyInfo)) {
 	if info.schemaDiff == nil {
 		return
 	}
-	subschemaWalk{enter: func(propertyPath, propertyName string, propertyDiff, parent *diff.SchemaDiff, underAllOf bool) {
+	schemawalk.Walker{Enter: func(propertyPath, propertyName string, propertyDiff, parent *diff.SchemaDiff, underAllOf bool) {
 		// A single-valued sub-schema present on one side only (items removed,
 		// say) has a nil Base or Revision. Every property check reads both and
 		// has nothing to say about a side that does not exist, so guard here
@@ -84,7 +84,7 @@ func (info mediaTypeInfo) walkProperties(processor func(p propertyInfo)) {
 			propertyDiff:  propertyDiff,
 			parent:        parent,
 		})
-	}}.walk("", "", info.schemaDiff, nil, false)
+	}}.Walk(info.schemaDiff)
 }
 
 // propertyInfo is what walkProperties hands its processor. It embeds
@@ -98,11 +98,11 @@ type propertyInfo struct {
 	parent       *diff.SchemaDiff
 }
 
-// newChange shadows the promoted body-level helper so the claim decision is
-// made against the property's own schema diff (WithSchema recomputes claimed,
-// so the second call overrides the body-level decision).
+// newChange shadows the promoted body-level helper so the change records the
+// property's own schema diff rather than the body's: the second WithSchema
+// call replaces the first.
 func (p propertyInfo) newChange(id string, args []any, comment string) ApiChange {
-	return p.mediaTypeInfo.newChange(id, args, comment).WithSchema(p.propertyDiff).
+	return p.mediaTypeInfo.newChange(id, args, comment).WithSchema(p.schemaDiff, p.propertyDiff, schemawalk.PropertyFullName(p.propertyPath, p.propertyName)).
 		WithDisclaimers(allOfDisclaimers(p.underAllOf, p.propertyDiff)).
 		WithGuards(propertyGuards(p.propertyDiff))
 }
diff --git a/checker/nullable_wrapping_test.go b/checker/nullable_wrapping_test.go
index 81151136..d13c751d 100644
--- a/checker/nullable_wrapping_test.go
+++ b/checker/nullable_wrapping_test.go
@@ -64,6 +64,15 @@ func TestNullableWrapping_SingleFindingPerLevel(t *testing.T) {
 		ids := nullableWrapChanges(t, "../data/checker/nullable_wrap_param_base.yaml", "../data/checker/nullable_wrap_param_revision.yaml")
 		require.Equal(t, []string{checker.RequestParameterBecameNullableId}, ids)
 	})
+	t.Run("header parameter", func(t *testing.T) {
+		ids := nullableWrapChanges(t, "../data/checker/nullable_wrap_header_property_base.yaml", "../data/checker/nullable_wrap_header_property_revision.yaml")
+		require.ElementsMatch(t, []string{
+			checker.RequestParameterBecameNullableId,         // X-Owner
+			checker.RequestParameterBecameNullableId,         // X-Status
+			checker.RequestParameterPropertyBecameNullableId, // X-Meta owner
+			checker.RequestParameterPropertyBecameNullableId, // X-Meta status
+		}, ids)
+	})
 }
 
 // The reverse direction: removing the wrapper reports one became-not-nullable
@@ -87,6 +96,15 @@ func TestNullableUnwrapping_SingleFindingPerLevel(t *testing.T) {
 		ids := nullableWrapChanges(t, "../data/checker/nullable_wrap_param_revision.yaml", "../data/checker/nullable_wrap_param_base.yaml")
 		require.Equal(t, []string{checker.RequestParameterBecameNotNullableId}, ids)
 	})
+	t.Run("header parameter", func(t *testing.T) {
+		ids := nullableWrapChanges(t, "../data/checker/nullable_wrap_header_property_revision.yaml", "../data/checker/nullable_wrap_header_property_base.yaml")
+		require.ElementsMatch(t, []string{
+			checker.RequestParameterBecameNotNullableId,         // X-Owner
+			checker.RequestParameterBecameNotNullableId,         // X-Status
+			checker.RequestParameterPropertyBecameNotNullableId, // X-Meta owner
+			checker.RequestParameterPropertyBecameNotNullableId, // X-Meta status
+		}, ids)
+	})
 	t.Run("response property", func(t *testing.T) {
 		ids := nullableWrapChanges(t, "../data/checker/nullable_wrap_response_revision.yaml", "../data/checker/nullable_wrap_response_base.yaml")
 		require.Equal(t, []string{checker.ResponsePropertyBecameNotNullableId}, ids)
diff --git a/checker/schemawalk/doc.go b/checker/schemawalk/doc.go
new file mode 100644
index 00000000..8e9c2eb7
--- /dev/null
+++ b/checker/schemawalk/doc.go
@@ -0,0 +1,3 @@
+// Package schemawalk visits the sub-schemas of a schema diff and names each by
+// its property path, the same path the checks use in their messages.
+package schemawalk
diff --git a/checker/schemawalk/references.go b/checker/schemawalk/references.go
new file mode 100644
index 00000000..c31c2d40
--- /dev/null
+++ b/checker/schemawalk/references.go
@@ -0,0 +1,236 @@
+package schemawalk
+
+import (
+	"iter"
+	"math"
+	"slices"
+	"strings"
+
+	"github.com/oasdiff/oasdiff/diff"
+)
+
+// References records the schemas inside a payload or parameter schema that
+// are referenced more than once. The walk goes into such a schema only through
+// its first reference, so this is where the other references are kept.
+type References struct {
+	shared []sharedSchema
+	// byPath finds a shared schema by the path the walk reached it at first.
+	byPath map[string]*sharedSchema
+	// counted holds the number of paths through each shared schema, filled in
+	// as changes ask.
+	counted map[*sharedSchema]counted
+}
+
+type sharedSchema struct {
+	name string
+	// paths reach the schema, one per reference, in walk order. The first is
+	// the one a walk continues through.
+	paths []string
+}
+
+// NewReferences walks a payload or parameter schema and records the schemas
+// inside it that are referenced more than once.
+func NewReferences(root *diff.SchemaDiff) References {
+	reaches := map[walkVisit][]string{}
+	var order []walkVisit
+	Walker{arrive: func(path string, visit walkVisit) {
+		if _, ok := reaches[visit]; !ok {
+			order = append(order, visit)
+		}
+		reaches[visit] = append(reaches[visit], path)
+	}}.Walk(root)
+
+	// A name for each schema that has one, at the path the walk took to it.
+	names := map[string]string{}
+	for _, visit := range order {
+		if name := componentName(visit.schemaDiff); name != "" {
+			if _, ok := names[reaches[visit][0]]; !ok {
+				names[reaches[visit][0]] = name
+			}
+		}
+	}
+
+	result := References{byPath: map[string]*sharedSchema{}, counted: map[*sharedSchema]counted{}}
+	for _, visit := range order {
+		paths := reaches[visit]
+		if len(paths) < 2 {
+			continue
+		}
+		result.shared = append(result.shared, sharedSchema{name: sharedSchemaName(names, paths[0]), paths: paths})
+	}
+	for i := range result.shared {
+		if _, ok := result.byPath[result.shared[i].paths[0]]; !ok {
+			result.byPath[result.shared[i].paths[0]] = &result.shared[i]
+		}
+	}
+	return result
+}
+
+// Shared describes the paths a change reaches through shared schemas.
+type Shared struct {
+	// Name is the name of the innermost shared schema the change is in or
+	// below, empty for a schema with none.
+	Name string
+	// Paths are the first paths the change is at, in walk order, the given
+	// path first.
+	Paths []string
+	// Count is the number of paths the change is at. It is zero when Cyclic.
+	Count int
+	// Cyclic is set when a cycle makes the number of paths unbounded.
+	Cyclic bool
+}
+
+// At describes the paths a change reported at path is at, listing at most
+// limit of them. It reports false when the change is in no shared schema.
+//
+// The walk goes into a shared schema once, so every recorded path runs through
+// the first reference to each shared schema around it. The other paths are
+// found by substituting each recorded reference for the first, at every shared
+// schema around the path. Counting adds up the references instead of listing
+// the paths, which can multiply into millions.
+func (r References) At(path string, limit int) (Shared, bool) {
+	found := r.enclosing(path, false)
+	if found == nil {
+		return Shared{}, false
+	}
+
+	shared := Shared{Name: found.name, Paths: []string{path}}
+	for other := range r.pathsAt(path, false) {
+		if len(shared.Paths) >= limit {
+			break
+		}
+		if !slices.Contains(shared.Paths, other) {
+			shared.Paths = append(shared.Paths, other)
+		}
+	}
+
+	count, ok := r.countAt(path, false, map[*sharedSchema]bool{})
+	if ok {
+		shared.Count = count
+	} else {
+		shared.Cyclic = true
+	}
+	return shared, true
+}
+
+// enclosing returns the innermost shared schema that path is in or below. When
+// strict is set, a schema reached at path itself does not count.
+func (r References) enclosing(path string, strict bool) *sharedSchema {
+	if strict {
+		if path == "" {
+			return nil
+		}
+		if i := strings.LastIndex(path, "/"); i >= 0 {
+			path = path[:i]
+		} else {
+			path = ""
+		}
+	}
+	return innermost(r.byPath, path)
+}
+
+// pathsAt yields every path that path stands for, in walk order. Through a
+// cycle there is no end to them, so a caller stops when it has enough.
+func (r References) pathsAt(path string, strict bool) iter.Seq[string] {
+	return func(yield func(string) bool) {
+		r.yieldPathsAt(path, strict, "", yield)
+	}
+}
+
+// yieldPathsAt yields every path that path stands for, followed by below. It
+// returns false once yield does. It passes yield down rather than ranging over
+// a nested iterator, so each path goes to the caller in one call however deep
+// the shared schemas nest.
+func (r References) yieldPathsAt(path string, strict bool, below string, yield func(string) bool) bool {
+	s := r.enclosing(path, strict)
+	if s == nil {
+		return yield(joinPath(path, below))
+	}
+	below = joinPath(strings.TrimPrefix(strings.TrimPrefix(path, s.paths[0]), "/"), below)
+	for _, reference := range s.paths {
+		if !r.yieldPathsAt(reference, true, below, yield) {
+			return false
+		}
+	}
+	return true
+}
+
+func joinPath(path, below string) string {
+	if below == "" {
+		return path
+	}
+	return PropertyFullName(path, below)
+}
+
+type counted struct {
+	count   int
+	bounded bool
+}
+
+// countAt is the number of paths path stands for, and false when a cycle makes
+// it unbounded. visiting holds the shared schemas being counted further up. A
+// count too large for an int is capped at math.MaxInt.
+func (r References) countAt(path string, strict bool, visiting map[*sharedSchema]bool) (int, bool) {
+	s := r.enclosing(path, strict)
+	if s == nil {
+		return 1, true
+	}
+	if c, ok := r.counted[s]; ok {
+		return c.count, c.bounded
+	}
+	if visiting[s] {
+		return 0, false
+	}
+	visiting[s] = true
+	defer delete(visiting, s)
+
+	count, bounded := 0, true
+	for _, reference := range s.paths {
+		n, ok := r.countAt(reference, true, visiting)
+		if !ok {
+			count, bounded = 0, false
+			break
+		}
+		count = min(count, math.MaxInt-n) + n
+	}
+	r.counted[s] = counted{count: count, bounded: bounded}
+	return count, bounded
+}
+
+// sharedSchemaName returns the name of the shared schema the walk first
+// reached at path. A shared schema written inline has no name of its own: it
+// is shared because the parser copied the schema it belongs to, as it does for
+// a $ref with a description beside it, and the copies keep their children. So
+// it takes the name of the closest named schema above it
+// (see TestSharedSchemaWrittenInlineIsNamedAfterItsComponent in checker).
+func sharedSchemaName(names map[string]string, path string) string {
+	return innermost(names, path)
+}
+
+// innermost returns the value at the longest of path and its prefixes that
+// has one.
+func innermost[V any](byPath map[string]V, path string) V {
+	for {
+		if v, ok := byPath[path]; ok {
+			return v
+		}
+		if path == "" {
+			var zero V
+			return zero
+		}
+		if i := strings.LastIndex(path, "/"); i >= 0 {
+			path = path[:i]
+		} else {
+			path = ""
+		}
+	}
+}
+
+// componentName prefers the revision's name: it is the one a reader will find
+// in the spec they are reviewing.
+func componentName(schemaDiff *diff.SchemaDiff) string {
+	if schemaDiff.RevisionComponent != "" {
+		return schemaDiff.RevisionComponent
+	}
+	return schemaDiff.BaseComponent
+}
diff --git a/checker/schemawalk/references_test.go b/checker/schemawalk/references_test.go
new file mode 100644
index 00000000..111b7d2a
--- /dev/null
+++ b/checker/schemawalk/references_test.go
@@ -0,0 +1,97 @@
+package schemawalk_test
+
+import (
+	"testing"
+
+	"github.com/oasdiff/oasdiff/checker/schemawalk"
+	"github.com/oasdiff/oasdiff/diff"
+	"github.com/stretchr/testify/require"
+)
+
+func properties(children map[string]*diff.SchemaDiff) *diff.SchemaDiff {
+	return &diff.SchemaDiff{PropertiesDiff: &diff.SchemasDiff{Modified: diff.ModifiedSchemasMap(children)}}
+}
+
+// A change in a schema two properties reach, and one below it, are at both.
+func TestReferences_At(t *testing.T) {
+	sharedDiff := properties(map[string]*diff.SchemaDiff{"inner": {}})
+	sharedDiff.RevisionComponent = "Shared"
+	references := schemawalk.NewReferences(properties(map[string]*diff.SchemaDiff{"a": sharedDiff, "b": sharedDiff}))
+
+	shared, ok := references.At("a", 10)
+	require.True(t, ok)
+	require.Equal(t, schemawalk.Shared{Name: "Shared", Paths: []string{"a", "b"}, Count: 2}, shared)
+
+	shared, ok = references.At("a/inner/x", 10)
+	require.True(t, ok)
+	require.Equal(t, []string{"a/inner/x", "b/inner/x"}, shared.Paths)
+}
+
+// A property whose name extends a shared one's is not below it.
+func TestReferences_AtStopsAtTheSegment(t *testing.T) {
+	shared := &diff.SchemaDiff{}
+	references := schemawalk.NewReferences(properties(map[string]*diff.SchemaDiff{"a": shared, "b": shared, "ab": {}}))
+
+	_, ok := references.At("ab", 10)
+	require.False(t, ok)
+}
+
+// A change in a shared schema inside another shared schema is at every
+// combination of their references, and the name is the inner schema's.
+func TestReferences_AtNested(t *testing.T) {
+	inner := &diff.SchemaDiff{}
+	inner.RevisionComponent = "Inner"
+	outer := properties(map[string]*diff.SchemaDiff{"x": inner, "y": inner})
+	references := schemawalk.NewReferences(properties(map[string]*diff.SchemaDiff{"a": outer, "b": outer}))
+
+	shared, ok := references.At("a/x/z", 10)
+	require.True(t, ok)
+	require.Equal(t, schemawalk.Shared{Name: "Inner", Paths: []string{"a/x/z", "b/x/z", "a/y/z", "b/y/z"}, Count: 4}, shared)
+}
+
+// Listing stops at the limit; the count still covers every path.
+func TestReferences_AtLimit(t *testing.T) {
+	inner := &diff.SchemaDiff{}
+	outer := properties(map[string]*diff.SchemaDiff{"x": inner, "y": inner})
+	references := schemawalk.NewReferences(properties(map[string]*diff.SchemaDiff{"a": outer, "b": outer}))
+
+	shared, ok := references.At("a/x/z", 2)
+	require.True(t, ok)
+	require.Equal(t, []string{"a/x/z", "b/x/z"}, shared.Paths)
+	require.Equal(t, 4, shared.Count)
+}
+
+// A schema that contains itself is at unboundedly many paths. Listing them
+// still ends at the limit.
+func TestReferences_AtCycle(t *testing.T) {
+	node := &diff.SchemaDiff{PropertiesDiff: &diff.SchemasDiff{Modified: diff.ModifiedSchemasMap{"name": {}}}}
+	node.PropertiesDiff.Modified["child"] = node
+	references := schemawalk.NewReferences(properties(map[string]*diff.SchemaDiff{"root": node}))
+
+	shared, ok := references.At("root/name", 3)
+	require.True(t, ok)
+	require.True(t, shared.Cyclic)
+	require.Zero(t, shared.Count)
+	require.Equal(t, []string{"root/name", "root/child/name", "root/child/child/name"}, shared.Paths)
+}
+
+// A shared schema with no name of its own takes the name of the innermost
+// named schema the walk passed through on the way to it.
+func TestReferences_InlineSharedSchemaIsNamedAfterItsComponent(t *testing.T) {
+	inline := &diff.SchemaDiff{}
+	component := properties(map[string]*diff.SchemaDiff{"x": inline, "y": inline})
+	component.RevisionComponent = "Component"
+	references := schemawalk.NewReferences(properties(map[string]*diff.SchemaDiff{"c": component}))
+
+	shared, ok := references.At("c/x", 10)
+	require.True(t, ok)
+	require.Equal(t, "Component", shared.Name)
+}
+
+// A schema reached once is not shared.
+func TestReferences_SchemaReachedOnce(t *testing.T) {
+	references := schemawalk.NewReferences(properties(map[string]*diff.SchemaDiff{"a": {}, "b": {}}))
+
+	_, ok := references.At("a", 10)
+	require.False(t, ok)
+}
diff --git a/checker/schemawalk/walk.go b/checker/schemawalk/walk.go
new file mode 100644
index 00000000..0fee6113
--- /dev/null
+++ b/checker/schemawalk/walk.go
@@ -0,0 +1,203 @@
+package schemawalk
+
+import (
+	"fmt"
+	"maps"
+	"slices"
+	"strings"
+
+	"github.com/getkin/kin-openapi/openapi3"
+	"github.com/oasdiff/oasdiff/diff"
+)
+
+// Walker recurses over a schema diff's sub-schemas once, so that a walk
+// using it supplies only the part that differs: what it emits, and where.
+type Walker struct {
+	// Enter is called for the node itself, before its name is appended to the
+	// path, so a caller receives the two separately.
+	Enter func(propertyPath string, propertyName string, schemaDiff *diff.SchemaDiff, parentDiff *diff.SchemaDiff, underAllOf bool)
+	// Properties is called for a node's own properties, after its name is
+	// appended, so the path already names the node they belong to.
+	Properties func(propertyPath string, schemaDiff *diff.SchemaDiff, underAllOf bool)
+	// A schema that several references reach is walked once, through the
+	// first: walking it once per reference would multiply at every level of a
+	// nested spec. NewReferences records the others.
+	seen map[walkVisit]struct{}
+	// arrive is called every time the walk reaches a schema, with the path it
+	// took, including when the schema was already visited and the walk does
+	// not go into it again.
+	arrive func(path string, visit walkVisit)
+}
+
+type walkVisit struct {
+	schemaDiff *diff.SchemaDiff
+	underAllOf bool
+}
+
+// Walk visits the sub-schemas of schemaDiff, starting from the schema itself.
+func (w Walker) Walk(schemaDiff *diff.SchemaDiff) {
+	w.walk("", "", schemaDiff, nil, false)
+}
+
+func (w Walker) walk(propertyPath string, propertyName string, schemaDiff *diff.SchemaDiff, parentDiff *diff.SchemaDiff, underAllOf bool) {
+	if w.seen == nil {
+		w.seen = make(map[walkVisit]struct{})
+	}
+	nodePath := propertyPath
+	if propertyName != "" {
+		nodePath = PropertyFullName(propertyPath, propertyName)
+	}
+
+	visit := walkVisit{schemaDiff: schemaDiff, underAllOf: underAllOf}
+	if w.arrive != nil {
+		w.arrive(nodePath, visit)
+	}
+	if _, ok := w.seen[visit]; ok {
+		return
+	}
+	w.seen[visit] = struct{}{}
+
+	if w.Enter != nil && (propertyName != "" || propertyPath != "") {
+		w.Enter(propertyPath, propertyName, schemaDiff, parentDiff, underAllOf)
+	}
+
+	propertyPath = nodePath
+
+	if schemaDiff.AllOfDiff != nil {
+		for _, v := range schemaDiff.AllOfDiff.Modified {
+			w.walk(PropertyFullName(propertyPath, fmt.Sprintf("allOf[%s]", v)), "", v.Diff, schemaDiff, true)
+		}
+	}
+
+	if schemaDiff.AnyOfDiff != nil {
+		for _, v := range schemaDiff.AnyOfDiff.Modified {
+			w.walk(PropertyFullName(propertyPath, fmt.Sprintf("anyOf[%s]", v)), "", v.Diff, schemaDiff, underAllOf)
+		}
+	}
+
+	if schemaDiff.OneOfDiff != nil {
+		for _, v := range schemaDiff.OneOfDiff.Modified {
+			w.walk(PropertyFullName(propertyPath, fmt.Sprintf("oneOf[%s]", v)), "", v.Diff, schemaDiff, underAllOf)
+		}
+	}
+
+	if schemaDiff.ItemsDiff != nil {
+		w.walk(PropertyFullName(propertyPath, "items"), "", schemaDiff.ItemsDiff, schemaDiff, underAllOf)
+	}
+
+	if schemaDiff.PropertiesDiff != nil {
+		if w.Properties != nil {
+			w.Properties(propertyPath, schemaDiff, underAllOf)
+		}
+		for _, name := range slices.Sorted(maps.Keys(schemaDiff.PropertiesDiff.Modified)) {
+			v := schemaDiff.PropertiesDiff.Modified[name]
+			w.walk(propertyPath, name, v, schemaDiff, underAllOf)
+		}
+	}
+
+	if schemaDiff.AdditionalPropertiesDiff != nil {
+		w.walk(PropertyFullName(propertyPath, "additionalProperties"), "", schemaDiff.AdditionalPropertiesDiff, schemaDiff, underAllOf)
+	}
+
+	// OpenAPI 3.1 / JSON Schema 2020-12 sub-schema fields
+	if schemaDiff.PrefixItemsDiff != nil {
+		for _, v := range schemaDiff.PrefixItemsDiff.Modified {
+			w.walk(fmt.Sprintf("%s/prefixItems[%s]", propertyPath, v), "", v.Diff, schemaDiff, underAllOf)
+		}
+	}
+
+	if schemaDiff.ContainsDiff != nil {
+		w.walk(fmt.Sprintf("%s/contains", propertyPath), "", schemaDiff.ContainsDiff, schemaDiff, underAllOf)
+	}
+
+	if schemaDiff.PropertyNamesDiff != nil {
+		w.walk(fmt.Sprintf("%s/propertyNames", propertyPath), "", schemaDiff.PropertyNamesDiff, schemaDiff, underAllOf)
+	}
+
+	if schemaDiff.UnevaluatedItemsDiff != nil {
+		w.walk(fmt.Sprintf("%s/unevaluatedItems", propertyPath), "", schemaDiff.UnevaluatedItemsDiff, schemaDiff, underAllOf)
+	}
+
+	if schemaDiff.UnevaluatedPropertiesDiff != nil {
+		w.walk(fmt.Sprintf("%s/unevaluatedProperties", propertyPath), "", schemaDiff.UnevaluatedPropertiesDiff, schemaDiff, underAllOf)
+	}
+
+	if schemaDiff.IfDiff != nil {
+		w.walk(fmt.Sprintf("%s/if", propertyPath), "", schemaDiff.IfDiff, schemaDiff, underAllOf)
+	}
+
+	if schemaDiff.ThenDiff != nil {
+		w.walk(fmt.Sprintf("%s/then", propertyPath), "", schemaDiff.ThenDiff, schemaDiff, underAllOf)
+	}
+
+	if schemaDiff.ElseDiff != nil {
+		w.walk(fmt.Sprintf("%s/else", propertyPath), "", schemaDiff.ElseDiff, schemaDiff, underAllOf)
+	}
+
+	if schemaDiff.NotDiff != nil {
+		w.walk(fmt.Sprintf("%s/not", propertyPath), "", schemaDiff.NotDiff, schemaDiff, underAllOf)
+	}
+
+	if schemaDiff.ContentSchemaDiff != nil {
+		w.walk(fmt.Sprintf("%s/contentSchema", propertyPath), "", schemaDiff.ContentSchemaDiff, schemaDiff, underAllOf)
+	}
+
+	if schemaDiff.PatternPropertiesDiff != nil {
+		for _, i := range slices.Sorted(maps.Keys(schemaDiff.PatternPropertiesDiff.Modified)) {
+			v := schemaDiff.PatternPropertiesDiff.Modified[i]
+			w.walk(fmt.Sprintf("%s/patternProperties[%s]", propertyPath, i), "", v, schemaDiff, underAllOf)
+		}
+	}
+
+	if schemaDiff.DependentSchemasDiff != nil {
+		for _, i := range slices.Sorted(maps.Keys(schemaDiff.DependentSchemasDiff.Modified)) {
+			v := schemaDiff.DependentSchemasDiff.Modified[i]
+			w.walk(fmt.Sprintf("%s/dependentSchemas[%s]", propertyPath, i), "", v, schemaDiff, underAllOf)
+		}
+	}
+}
+
+func ModifiedProperties(schemaDiff *diff.SchemaDiff, processor func(propertyPath string, propertyName string, propertyItem *diff.SchemaDiff, propertyParentItem *diff.SchemaDiff)) {
+	if schemaDiff == nil {
+		return
+	}
+
+	Walker{Enter: func(propertyPath string, propertyName string, propertyItem *diff.SchemaDiff, propertyParentItem *diff.SchemaDiff, _ bool) {
+		processor(propertyPath, propertyName, propertyItem, propertyParentItem)
+	}}.Walk(schemaDiff)
+}
+
+func AddedProperties(schemaDiff *diff.SchemaDiff, processor func(propertyPath string, propertyName string, propertyItem *openapi3.Schema, propertyParentDiff *diff.SchemaDiff, underAllOf bool)) {
+	if schemaDiff == nil {
+		return
+	}
+
+	Walker{Properties: func(propertyPath string, sd *diff.SchemaDiff, underAllOf bool) {
+		for _, name := range sd.PropertiesDiff.Added {
+			processor(propertyPath, name, sd.Revision.Properties[name].Value, sd, underAllOf)
+		}
+	}}.Walk(schemaDiff)
+}
+
+func DeletedProperties(schemaDiff *diff.SchemaDiff, processor func(propertyPath string, propertyName string, propertyItem *openapi3.Schema, propertyParentDiff *diff.SchemaDiff, underAllOf bool)) {
+	if schemaDiff == nil {
+		return
+	}
+
+	Walker{Properties: func(propertyPath string, sd *diff.SchemaDiff, underAllOf bool) {
+		for _, name := range sd.PropertiesDiff.Deleted {
+			processor(propertyPath, name, sd.Base.Properties[name].Value, sd, underAllOf)
+		}
+	}}.Walk(schemaDiff)
+}
+
+// PropertyFullName appends property names to a path, separated by "/". It is
+// how the walk names a sub-schema, so a check that names one in a message
+// uses it too.
+func PropertyFullName(propertyPath string, propertyNames ...string) string {
+	fullName := strings.Join(propertyNames, "/")
+	if propertyPath != "" {
+		fullName = propertyPath + "/" + fullName
+	}
+	return fullName
+}
diff --git a/checker/subschema_walk_test.go b/checker/schemawalk/walk_test.go
similarity index 78%
rename from checker/subschema_walk_test.go
rename to checker/schemawalk/walk_test.go
index 6bd5f01f..ddb59f66 100644
--- a/checker/subschema_walk_test.go
+++ b/checker/schemawalk/walk_test.go
@@ -1,10 +1,11 @@
-package checker
+package schemawalk_test
 
 import (
 	"reflect"
 	"strings"
 	"testing"
 
+	"github.com/oasdiff/oasdiff/checker/schemawalk"
 	"github.com/oasdiff/oasdiff/diff"
 	"github.com/stretchr/testify/require"
 )
@@ -16,7 +17,7 @@ var notTraversed = map[string]string{
 	"DefsDiff": "$defs is a namespace of schemas reached through $ref, so a change to one is reported where it is used; walking it as well would report the change twice",
 }
 
-// A sub-schema field added to SchemaDiff has to be added to subschemaWalk, or
+// A sub-schema field added to SchemaDiff has to be added to the walk, or
 // every check built on the walk silently stops seeing changes under it. That is
 // a quiet failure: the checks keep passing, on less of the document.
 //
@@ -30,11 +31,11 @@ func TestSubschemaTraversalIsComplete(t *testing.T) {
 			putSubschema(t, root, name, target)
 
 			reached := false
-			subschemaWalk{enter: func(_ string, _ string, schemaDiff *diff.SchemaDiff, _ *diff.SchemaDiff, _ bool) {
+			schemawalk.Walker{Enter: func(_ string, _ string, schemaDiff *diff.SchemaDiff, _ *diff.SchemaDiff, _ bool) {
 				if schemaDiff == target {
 					reached = true
 				}
-			}}.walk("", "", root, nil, false)
+			}}.Walk(root)
 
 			if reason, ok := notTraversed[name]; ok {
 				require.Falsef(t, reached,
@@ -42,13 +43,36 @@ func TestSubschemaTraversalIsComplete(t *testing.T) {
 				return
 			}
 			require.Truef(t, reached,
-				"subschemaWalk does not descend into SchemaDiff.%s\n"+
+				"the walk does not descend into SchemaDiff.%s\n"+
 					"  every check built on the walk will miss changes under it\n"+
 					"  add it to the walk, or to notTraversed with a reason", name)
 		})
 	}
 }
 
+// Two properties at every level share the same child. A path-by-path walk
+// would invoke the callback 2^20 times for this small acyclic graph.
+func TestSubschemaWalkSharedDiamondVisitsEachContextOnce(t *testing.T) {
+	const depth = 20
+	child := &diff.SchemaDiff{}
+	for range depth {
+		child = &diff.SchemaDiff{
+			PropertiesDiff: &diff.SchemasDiff{
+				Modified: diff.ModifiedSchemasMap{
+					"left":  child,
+					"right": child,
+				},
+			},
+		}
+	}
+
+	visits := 0
+	schemawalk.Walker{Enter: func(_ string, _ string, _ *diff.SchemaDiff, _ *diff.SchemaDiff, _ bool) {
+		visits++
+	}}.Walk(child)
+	require.Equal(t, depth, visits)
+}
+
 // putSubschema sets the named SchemaDiff field to a value holding target, in
 // whichever shape that field uses to carry sub-schemas.
 func putSubschema(t *testing.T, schemaDiff *diff.SchemaDiff, field string, target *diff.SchemaDiff) {
diff --git a/checker/shared_schema.go b/checker/shared_schema.go
new file mode 100644
index 00000000..a3dd8b33
--- /dev/null
+++ b/checker/shared_schema.go
@@ -0,0 +1,118 @@
+package checker
+
+import (
+	"strings"
+
+	"github.com/oasdiff/oasdiff/checker/schemawalk"
+	"github.com/oasdiff/oasdiff/diff"
+)
+
+const (
+	SharedSchemaDetailNameId       = "shared-schema-detail-name"
+	SharedSchemaDetailAlsoId       = "shared-schema-detail-also"
+	SharedSchemaDetailAlsoMoreId   = "shared-schema-detail-also-more"
+	SharedSchemaDetailAlsoCyclicId = "shared-schema-detail-also-cyclic"
+)
+
+// sharedSchemaProperties is how many properties a shared schema lists. Over
+// the APIs-guru corpus and the GitHub REST API description, a change in a
+// shared schema is at three properties or fewer in 59% of cases.
+const sharedSchemaProperties = 3
+
+// SharedSchema is the schema several properties of a payload reach, attached
+// to a change in it or below it.
+type SharedSchema struct {
+	// Name is empty for a schema that is not a components.schemas entry, and
+	// is not inside one.
+	Name string `json:"name,omitempty" yaml:"name,omitempty"`
+	// Properties are the first few properties the change is at, the one it is
+	// reported at first.
+	Properties []string `json:"properties" yaml:"properties"`
+	// Count is the number of properties the change is at. It is zero when
+	// Cyclic.
+	Count int `json:"count,omitempty" yaml:"count,omitempty"`
+	// Cyclic is set when a cycle makes the number of properties unbounded.
+	Cyclic bool `json:"cyclic,omitempty" yaml:"cyclic,omitempty"`
+}
+
+// detail renders the shared schema as a message detail: the other properties
+// it lists, and how many more there are.
+func (s *SharedSchema) detail(l Localizer, format func([]any) []any) string {
+	if s == nil {
+		return ""
+	}
+
+	parts := []string{}
+	if s.Name != "" {
+		parts = append(parts, l(SharedSchemaDetailNameId, format([]any{s.Name})...))
+	}
+	if others := s.Properties[1:]; len(others) > 0 {
+		listed := make([]string, len(others))
+		for i, other := range format(toAny(others)) {
+			listed[i] = interfaceToString(other)
+		}
+		list := strings.Join(listed, ", ")
+		switch more := s.Count - len(s.Properties); {
+		case s.Cyclic:
+			parts = append(parts, l(SharedSchemaDetailAlsoCyclicId, list))
+		case more > 0:
+			parts = append(parts, l(SharedSchemaDetailAlsoMoreId, list, more))
+		default:
+			parts = append(parts, l(SharedSchemaDetailAlsoId, list))
+		}
+	}
+	if len(parts) == 0 {
+		return ""
+	}
+
+	return "(" + strings.Join(parts, ", ") + ")"
+}
+
+func toAny(values []string) []any {
+	result := make([]any, len(values))
+	for i, v := range values {
+		result[i] = v
+	}
+	return result
+}
+
+// attachSharedSchemas handles a schema that several properties of the same
+// payload reference. The walk goes into such a schema only through its first
+// reference, so a change inside it is found once, at one property. This names
+// the schema on the change and lists the other properties it is at.
+func attachSharedSchemas(changes Changes) Changes {
+	references := referencesByRoot{}
+	for i, change := range changes {
+		changes[i] = attachSharedSchema(change, references)
+	}
+	return changes
+}
+
+// attachSharedSchema returns the change with its shared schema, or unchanged
+// if it is in none.
+func attachSharedSchema(change Change, references referencesByRoot) Change {
+	apiChange, ok := change.(ApiChange)
+	if !ok || apiChange.root == nil || apiChange.propertyPath == "" {
+		return change
+	}
+
+	shared, ok := references.of(apiChange.root).At(apiChange.propertyPath, sharedSchemaProperties)
+	if !ok {
+		return change
+	}
+
+	return apiChange.WithSharedSchema(&SharedSchema{Name: shared.Name, Properties: shared.Paths, Count: shared.Count, Cyclic: shared.Cyclic})
+}
+
+// referencesByRoot builds the references of each root once, however many
+// changes below it ask.
+type referencesByRoot map[*diff.SchemaDiff]schemawalk.References
+
+func (r referencesByRoot) of(root *diff.SchemaDiff) schemawalk.References {
+	references, ok := r[root]
+	if !ok {
+		references = schemawalk.NewReferences(root)
+		r[root] = references
+	}
+	return references
+}
diff --git a/checker/shared_schema_internal_test.go b/checker/shared_schema_internal_test.go
new file mode 100644
index 00000000..e88ed46b
--- /dev/null
+++ b/checker/shared_schema_internal_test.go
@@ -0,0 +1,60 @@
+package checker
+
+import (
+	"testing"
+
+	"github.com/oasdiff/oasdiff/diff"
+	"github.com/stretchr/testify/require"
+)
+
+// sharedRoot is a payload whose properties a and b reference one schema.
+func sharedRoot() (root *diff.SchemaDiff, shared *diff.SchemaDiff) {
+	shared = &diff.SchemaDiff{}
+	root = &diff.SchemaDiff{PropertiesDiff: &diff.SchemasDiff{Modified: diff.ModifiedSchemasMap{"a": shared, "b": shared}}}
+	return root, shared
+}
+
+// A change in a shared schema stays one change, at the property it was found
+// at, and lists the others.
+func TestAttachSharedSchemas_OneChange(t *testing.T) {
+	root, shared := sharedRoot()
+	change := ApiChange{Id: "change_id", Args: []any{"a", "200"}}.WithSchema(root, shared, "a")
+
+	result := attachSharedSchemas(Changes{change})
+
+	require.Len(t, result, 1)
+	require.Equal(t, []any{"a", "200"}, result[0].GetArgs())
+	require.Equal(t, &SharedSchema{Properties: []string{"a", "b"}, Count: 2}, result[0].(ApiChange).GetSharedSchema())
+}
+
+// A change at the root, or with no schema, is in no shared schema.
+func TestAttachSharedSchemas_NotShared(t *testing.T) {
+	root, _ := sharedRoot()
+	atRoot := ApiChange{Id: "change_id"}.WithSchema(root, root, "")
+	noSchema := ApiChange{Id: "change_id"}
+
+	result := attachSharedSchemas(Changes{atRoot, noSchema})
+
+	require.Nil(t, result[0].(ApiChange).GetSharedSchema())
+	require.Nil(t, result[1].(ApiChange).GetSharedSchema())
+}
+
+// The detail lists the properties after the first and counts the ones not
+// listed.
+func TestSharedSchemaDetail(t *testing.T) {
+	l := NewLocalizer("en")
+	for _, tc := range []struct {
+		name   string
+		shared SharedSchema
+		want   string
+	}{
+		{"all listed", SharedSchema{Name: "Id", Properties: []string{"a", "b", "c"}, Count: 3}, "(shared schema: `Id`, also at `b`, `c`)"},
+		{"more", SharedSchema{Name: "Id", Properties: []string{"a", "b", "c"}, Count: 7}, "(shared schema: `Id`, also at `b`, `c` and 4 more)"},
+		{"cyclic", SharedSchema{Name: "Id", Properties: []string{"a", "b", "c"}, Cyclic: true}, "(shared schema: `Id`, also at `b`, `c` and more)"},
+		{"no name", SharedSchema{Properties: []string{"a", "b"}, Count: 2}, "(also at `b`)"},
+	} {
+		t.Run(tc.name, func(t *testing.T) {
+			require.Equal(t, tc.want, tc.shared.detail(l, quotedValues))
+		})
+	}
+}
diff --git a/checker/shared_schema_test.go b/checker/shared_schema_test.go
new file mode 100644
index 00000000..f788723d
--- /dev/null
+++ b/checker/shared_schema_test.go
@@ -0,0 +1,174 @@
+package checker_test
+
+import (
+	"testing"
+
+	"github.com/TwiN/go-color"
+	"github.com/oasdiff/oasdiff/checker"
+	"github.com/oasdiff/oasdiff/diff"
+	"github.com/stretchr/testify/require"
+)
+
+// sharedSchemaChanges runs one check over a fixture pair under
+// data/checker, named without its _base or _revision suffix.
+func sharedSchemaChanges(t *testing.T, fixture string, check checker.BackwardCompatibilityCheck) checker.Changes {
+	t.Helper()
+	base, err := open("../data/checker/" + fixture + "_base.yaml")
+	require.NoError(t, err)
+	revision, err := open("../data/checker/" + fixture + "_revision.yaml")
+	require.NoError(t, err)
+	d, sources, err := diff.GetWithOperationsSourcesMap(diff.NewConfig(), base, revision)
+	require.NoError(t, err)
+	return checker.CheckBackwardCompatibilityUntilLevel(singleCheckConfig(check), d, sources, checker.INFO)
+}
+
+// sharedAt returns, for each change, the property it is reported at and the
+// shared schema attached to it.
+func sharedAt(t *testing.T, changes checker.Changes) map[string]*checker.SharedSchema {
+	t.Helper()
+	result := map[string]*checker.SharedSchema{}
+	for _, change := range changes {
+		apiChange := change.(checker.ApiChange)
+		require.NotNil(t, apiChange.GetSharedSchema(), "%s at %v has no shared schema", apiChange.Id, apiChange.Args)
+		require.NotContains(t, result, apiChange.GetSharedSchema().Properties[0])
+		result[apiChange.GetSharedSchema().Properties[0]] = apiChange.GetSharedSchema()
+	}
+	return result
+}
+
+// The walk reaches Shared through left only, so the change is reported at
+// left, naming right as well.
+func TestSharedSchemaChangeListsTheOtherProperty(t *testing.T) {
+	changes := sharedSchemaChanges(t, "shared_schema", checker.ResponseOptionalPropertyUpdatedCheck)
+
+	require.Equal(t, map[string]*checker.SharedSchema{
+		"left/extra": {Name: "Shared", Properties: []string{"left/extra", "right/extra"}, Count: 2},
+	}, sharedAt(t, changes))
+	require.Contains(t, changes[0].GetUncolorizedText(checker.NewLocalizer("en")), "(shared schema: `Shared`, also at `right/extra`)")
+}
+
+// In colored output, the values in the shared schema detail are formatted the
+// same way as the message arguments.
+func TestSharedSchemaDetailIsColoredLikeTheArguments(t *testing.T) {
+	changes := sharedSchemaChanges(t, "shared_schema", checker.ResponseOptionalPropertyUpdatedCheck)
+
+	text := changes[0].GetText(checker.NewLocalizer("en"))
+	require.Contains(t, text, color.InBold("'left/extra'"))
+	require.Contains(t, text, "(shared schema: "+color.InBold("'Shared'")+", also at "+color.InBold("'right/extra'")+")")
+}
+
+func TestSharedSchemaDetailIsLocalized(t *testing.T) {
+	changes := sharedSchemaChanges(t, "shared_schema", checker.ResponseOptionalPropertyUpdatedCheck)
+
+	require.Contains(t, changes[0].GetUncolorizedText(checker.NewLocalizer("es")), "(esquema compartido: `Shared`, también en `right/extra`)")
+}
+
+// The properties come out in the same order on every run.
+func TestSharedSchemaChangeOrderIsStable(t *testing.T) {
+	first := sharedSchemaChanges(t, "shared_schema", checker.ResponseOptionalPropertyUpdatedCheck)
+	for range 30 {
+		require.Equal(t, first, sharedSchemaChanges(t, "shared_schema", checker.ResponseOptionalPropertyUpdatedCheck))
+	}
+}
+
+// userId and customerId mean different things but share Id, so a pattern
+// added to Id names both: one property of a schema referenced from the same
+// parent twice is not left out. Each operation reports it once.
+func TestSharedSchemaChangeListsEachPropertyOfOneParent(t *testing.T) {
+	changes := sharedSchemaChanges(t, "shared_schema_two_properties", checker.ResponsePatternAddedOrChangedCheck)
+
+	operations := map[string]*checker.SharedSchema{}
+	for _, change := range changes {
+		require.NotContains(t, operations, change.GetPath())
+		operations[change.GetPath()] = change.(checker.ApiChange).GetSharedSchema()
+	}
+	require.Equal(t, map[string]*checker.SharedSchema{
+		"/orders":   {Name: "Id", Properties: []string{"customerId", "userId"}, Count: 2},
+		"/accounts": {Name: "Id", Properties: []string{"customerId", "ownerId", "userId"}, Count: 3},
+	}, operations)
+}
+
+// Shared is reached through First and Second, which are different parents,
+// and each of those through two properties of the payload, so the change is at
+// four properties. The first three are listed, and the count includes the
+// fourth.
+func TestSharedSchemaUnderTwoParentsCountsEveryProperty(t *testing.T) {
+	changes := sharedSchemaChanges(t, "shared_schema_two_parents", checker.ResponseOptionalPropertyUpdatedCheck)
+
+	inShared := checker.Changes{}
+	for _, change := range changes {
+		if change.(checker.ApiChange).GetSharedSchema() != nil && change.(checker.ApiChange).GetSharedSchema().Name == "Shared" {
+			inShared = append(inShared, change)
+		}
+	}
+	require.Equal(t, map[string]*checker.SharedSchema{
+		"first/shared/extra": {Name: "Shared", Properties: []string{"first/shared/extra", "third/shared/extra", "fourth/shared/extra"}, Count: 4},
+	}, sharedAt(t, inShared))
+	require.Contains(t, inShared[0].GetUncolorizedText(checker.NewLocalizer("en")), "(shared schema: `Shared`, also at `third/shared/extra`, `fourth/shared/extra` and 1 more)")
+}
+
+// Inner is shared inside Outer, which is itself shared, so the change is at
+// every combination of the two: p/a, q/a, p/b and q/b.
+func TestNestedSharedSchemaCountsEveryProperty(t *testing.T) {
+	changes := sharedSchemaChanges(t, "shared_schema_nested", checker.ResponsePatternAddedOrChangedCheck)
+
+	require.Equal(t, map[string]*checker.SharedSchema{
+		"p/a/id": {Name: "Inner", Properties: []string{"p/a/id", "q/a/id", "p/b/id"}, Count: 4},
+	}, sharedAt(t, changes))
+}
+
+// A change below the shared schema, not in it, lists the other properties
+// too, with the rest of its path appended.
+func TestChangeBelowASharedSchemaListsTheOtherProperty(t *testing.T) {
+	changes := sharedSchemaChanges(t, "shared_schema_inner_change", checker.ResponsePropertyTypeChangedCheck)
+
+	require.Equal(t, map[string]*checker.SharedSchema{
+		"left/id": {Name: "Shared", Properties: []string{"left/id", "right/id"}, Count: 2},
+	}, sharedAt(t, changes))
+}
+
+// The required list is Shared's own, so the change is at the properties that
+// hold Shared, as in the response check.
+func TestRequestPropertyBecameRequiredInASharedSchemaListsTheOtherProperty(t *testing.T) {
+	changes := sharedSchemaChanges(t, "shared_schema_request_required", checker.RequestPropertyRequiredUpdatedCheck)
+
+	require.Equal(t, map[string]*checker.SharedSchema{
+		"left": {Name: "Shared", Properties: []string{"left", "right"}, Count: 2},
+	}, sharedAt(t, changes))
+}
+
+// left and right reference Holder's inner property, so the schema they share
+// is named after Holder, the component it is in.
+func TestSharedSchemaReachedThroughARefIntoAComponentIsNamedAfterIt(t *testing.T) {
+	changes := sharedSchemaChanges(t, "shared_schema_ref_into_component", checker.ResponseOptionalPropertyUpdatedCheck)
+
+	require.Equal(t, map[string]*checker.SharedSchema{
+		"left/extra": {Name: "Holder", Properties: []string{"left/extra", "right/extra"}, Count: 2},
+	}, sharedAt(t, changes))
+	require.Contains(t, changes[0].GetUncolorizedText(checker.NewLocalizer("en")), "(shared schema: `Holder`, also at `right/extra`)")
+}
+
+// A description beside each $ref to Address makes the parser copy Address
+// once per property. The copies share their children, so zip is what both
+// properties reach, and it is named after Address, the schema it belongs to.
+func TestSharedSchemaWrittenInlineIsNamedAfterItsComponent(t *testing.T) {
+	changes := sharedSchemaChanges(t, "shared_schema_override", checker.ResponsePatternAddedOrChangedCheck)
+
+	require.Equal(t, map[string]*checker.SharedSchema{
+		"billing/zip": {Name: "Address", Properties: []string{"billing/zip", "shipping/zip"}, Count: 2},
+	}, sharedAt(t, changes))
+}
+
+// A schema used once gets no shared schema.
+func TestSchemaUsedOnceHasNoSharedSchema(t *testing.T) {
+	base, err := open("../data/component-renamed1.yaml")
+	require.NoError(t, err)
+	revision, err := open("../data/component-renamed2.yaml")
+	require.NoError(t, err)
+	d, sources, err := diff.GetWithOperationsSourcesMap(diff.NewConfig(), base, revision)
+	require.NoError(t, err)
+	changes := checker.CheckBackwardCompatibilityUntilLevel(singleCheckConfig(checker.ResponseOptionalPropertyUpdatedCheck), d, sources, checker.INFO)
+
+	require.Len(t, changes, 1)
+	require.Nil(t, changes[0].(checker.ApiChange).GetSharedSchema())
+}
diff --git a/checker/subschema_walk.go b/checker/subschema_walk.go
deleted file mode 100644
index a8b252c9..00000000
--- a/checker/subschema_walk.go
+++ /dev/null
@@ -1,153 +0,0 @@
-package checker
-
-import (
-	"fmt"
-
-	"github.com/getkin/kin-openapi/openapi3"
-	"github.com/oasdiff/oasdiff/diff"
-)
-
-// subschemaWalk recurses over a schema diff's sub-schemas once, so that a walk
-// using it supplies only the part that differs: what it emits, and where.
-type subschemaWalk struct {
-	// enter is called for the node itself, before its name is appended to the
-	// path, so a caller receives the two separately.
-	enter func(propertyPath string, propertyName string, schemaDiff *diff.SchemaDiff, parentDiff *diff.SchemaDiff, underAllOf bool)
-	// properties is called for a node's own properties, after its name is
-	// appended, so the path already names the node they belong to.
-	properties func(propertyPath string, schemaDiff *diff.SchemaDiff, underAllOf bool)
-}
-
-func (w subschemaWalk) walk(propertyPath string, propertyName string, schemaDiff *diff.SchemaDiff, parentDiff *diff.SchemaDiff, underAllOf bool) {
-	if w.enter != nil && (propertyName != "" || propertyPath != "") {
-		w.enter(propertyPath, propertyName, schemaDiff, parentDiff, underAllOf)
-	}
-
-	if propertyName != "" {
-		propertyPath = propertyFullName(propertyPath, propertyName)
-	}
-
-	if schemaDiff.AllOfDiff != nil {
-		for _, v := range schemaDiff.AllOfDiff.Modified {
-			w.walk(propertyFullName(propertyPath, fmt.Sprintf("allOf[%s]", v)), "", v.Diff, schemaDiff, true)
-		}
-	}
-
-	if schemaDiff.AnyOfDiff != nil {
-		for _, v := range schemaDiff.AnyOfDiff.Modified {
-			w.walk(propertyFullName(propertyPath, fmt.Sprintf("anyOf[%s]", v)), "", v.Diff, schemaDiff, underAllOf)
-		}
-	}
-
-	if schemaDiff.OneOfDiff != nil {
-		for _, v := range schemaDiff.OneOfDiff.Modified {
-			w.walk(propertyFullName(propertyPath, fmt.Sprintf("oneOf[%s]", v)), "", v.Diff, schemaDiff, underAllOf)
-		}
-	}
-
-	if schemaDiff.ItemsDiff != nil {
-		w.walk(propertyFullName(propertyPath, "items"), "", schemaDiff.ItemsDiff, schemaDiff, underAllOf)
-	}
-
-	if schemaDiff.PropertiesDiff != nil {
-		if w.properties != nil {
-			w.properties(propertyPath, schemaDiff, underAllOf)
-		}
-		for name, v := range schemaDiff.PropertiesDiff.Modified {
-			w.walk(propertyPath, name, v, schemaDiff, underAllOf)
-		}
-	}
-
-	if schemaDiff.AdditionalPropertiesDiff != nil {
-		w.walk(propertyFullName(propertyPath, "additionalProperties"), "", schemaDiff.AdditionalPropertiesDiff, schemaDiff, underAllOf)
-	}
-
-	// OpenAPI 3.1 / JSON Schema 2020-12 sub-schema fields
-	if schemaDiff.PrefixItemsDiff != nil {
-		for _, v := range schemaDiff.PrefixItemsDiff.Modified {
-			w.walk(fmt.Sprintf("%s/prefixItems[%s]", propertyPath, v), "", v.Diff, schemaDiff, underAllOf)
-		}
-	}
-
-	if schemaDiff.ContainsDiff != nil {
-		w.walk(fmt.Sprintf("%s/contains", propertyPath), "", schemaDiff.ContainsDiff, schemaDiff, underAllOf)
-	}
-
-	if schemaDiff.PropertyNamesDiff != nil {
-		w.walk(fmt.Sprintf("%s/propertyNames", propertyPath), "", schemaDiff.PropertyNamesDiff, schemaDiff, underAllOf)
-	}
-
-	if schemaDiff.UnevaluatedItemsDiff != nil {
-		w.walk(fmt.Sprintf("%s/unevaluatedItems", propertyPath), "", schemaDiff.UnevaluatedItemsDiff, schemaDiff, underAllOf)
-	}
-
-	if schemaDiff.UnevaluatedPropertiesDiff != nil {
-		w.walk(fmt.Sprintf("%s/unevaluatedProperties", propertyPath), "", schemaDiff.UnevaluatedPropertiesDiff, schemaDiff, underAllOf)
-	}
-
-	if schemaDiff.IfDiff != nil {
-		w.walk(fmt.Sprintf("%s/if", propertyPath), "", schemaDiff.IfDiff, schemaDiff, underAllOf)
-	}
-
-	if schemaDiff.ThenDiff != nil {
-		w.walk(fmt.Sprintf("%s/then", propertyPath), "", schemaDiff.ThenDiff, schemaDiff, underAllOf)
-	}
-
-	if schemaDiff.ElseDiff != nil {
-		w.walk(fmt.Sprintf("%s/else", propertyPath), "", schemaDiff.ElseDiff, schemaDiff, underAllOf)
-	}
-
-	if schemaDiff.NotDiff != nil {
-		w.walk(fmt.Sprintf("%s/not", propertyPath), "", schemaDiff.NotDiff, schemaDiff, underAllOf)
-	}
-
-	if schemaDiff.ContentSchemaDiff != nil {
-		w.walk(fmt.Sprintf("%s/contentSchema", propertyPath), "", schemaDiff.ContentSchemaDiff, schemaDiff, underAllOf)
-	}
-
-	if schemaDiff.PatternPropertiesDiff != nil {
-		for i, v := range schemaDiff.PatternPropertiesDiff.Modified {
-			w.walk(fmt.Sprintf("%s/patternProperties[%s]", propertyPath, i), "", v, schemaDiff, underAllOf)
-		}
-	}
-
-	if schemaDiff.DependentSchemasDiff != nil {
-		for i, v := range schemaDiff.DependentSchemasDiff.Modified {
-			w.walk(fmt.Sprintf("%s/dependentSchemas[%s]", propertyPath, i), "", v, schemaDiff, underAllOf)
-		}
-	}
-}
-
-func checkModifiedPropertiesDiff(schemaDiff *diff.SchemaDiff, processor func(propertyPath string, propertyName string, propertyItem *diff.SchemaDiff, propertyParentItem *diff.SchemaDiff)) {
-	if schemaDiff == nil {
-		return
-	}
-
-	subschemaWalk{enter: func(propertyPath string, propertyName string, propertyItem *diff.SchemaDiff, propertyParentItem *diff.SchemaDiff, _ bool) {
-		processor(propertyPath, propertyName, propertyItem, propertyParentItem)
-	}}.walk("", "", schemaDiff, nil, false)
-}
-
-func checkAddedPropertiesDiff(schemaDiff *diff.SchemaDiff, processor func(propertyPath string, propertyName string, propertyItem *openapi3.Schema, propertyParentDiff *diff.SchemaDiff, underAllOf bool)) {
-	if schemaDiff == nil {
-		return
-	}
-
-	subschemaWalk{properties: func(propertyPath string, sd *diff.SchemaDiff, underAllOf bool) {
-		for _, name := range sd.PropertiesDiff.Added {
-			processor(propertyPath, name, sd.Revision.Properties[name].Value, sd, underAllOf)
-		}
-	}}.walk("", "", schemaDiff, nil, false)
-}
-
-func checkDeletedPropertiesDiff(schemaDiff *diff.SchemaDiff, processor func(propertyPath string, propertyName string, propertyItem *openapi3.Schema, propertyParentDiff *diff.SchemaDiff, underAllOf bool)) {
-	if schemaDiff == nil {
-		return
-	}
-
-	subschemaWalk{properties: func(propertyPath string, sd *diff.SchemaDiff, underAllOf bool) {
-		for _, name := range sd.PropertiesDiff.Deleted {
-			processor(propertyPath, name, sd.Base.Properties[name].Value, sd, underAllOf)
-		}
-	}}.walk("", "", schemaDiff, nil, false)
-}
diff --git a/checker/transition_claims.go b/checker/transition_claims.go
index 52aba6da..b2e6a84e 100644
--- a/checker/transition_claims.go
+++ b/checker/transition_claims.go
@@ -26,9 +26,9 @@ import (
 //     transition never drops its own reporters, so its finding always
 //     survives.
 //
-// The decision is made when a change is created: ApiChange.WithSchema
-// consults this table (see claimedByTransition), so checkers contain no
-// suppression logic.
+// Each change records the schema node it was computed from
+// (ApiChange.WithSchema), and claimedByTransition decides from that node, so
+// checkers contain no suppression logic.
 type transition struct {
 	// name identifies the transition in the published change model.
 	name string
@@ -179,9 +179,18 @@ var transitions = []transition{
 	},
 }
 
+// dropClaimed removes the changes a recognized transition explains, which the
+// transition reports instead.
+func dropClaimed(changes Changes) Changes {
+	return slices.DeleteFunc(changes, func(change Change) bool {
+		apiChange, ok := change.(ApiChange)
+		return ok && claimedByTransition(apiChange.schema, apiChange.Id)
+	})
+}
+
 // claimedByTransition reports whether a change with the given rule id,
 // computed from the given schema node, is a raw reflection of a recognized
-// transition there and should be suppressed. Called by ApiChange.WithSchema.
+// transition there and should be suppressed.
 //
 // Kind matching: the caller does not state the change's kind; it is looked up
 // from the rule's registry entry (rules.go), so the pairing between a
diff --git a/checker/transition_claims_internal_test.go b/checker/transition_claims_internal_test.go
index b5431734..77cbcefd 100644
--- a/checker/transition_claims_internal_test.go
+++ b/checker/transition_claims_internal_test.go
@@ -66,7 +66,24 @@ func TestClaimedByTransition(t *testing.T) {
 	require.False(t, claimedByTransition(nullable, "no-such-rule"), "unregistered id")
 	require.False(t, claimedByTransition(&diff.SchemaDiff{}, RequestPropertyTypeChangedId), "no transition present")
 
-	// WithSchema is the construction-time entry point for the decision.
-	require.True(t, ApiChange{Id: RequestPropertyEnumValueRemovedId}.WithSchema(nullable).claimed)
-	require.False(t, ApiChange{Id: RequestPropertyEnumValueRemovedId}.WithSchema(nil).claimed)
+	// A change keeps the last node recorded for it, and is claimed from that
+	// node: a property's own diff replaces the body's it was first given.
+	change := ApiChange{Id: RequestPropertyEnumValueRemovedId}.WithSchema(nil, &diff.SchemaDiff{}, "").WithSchema(nil, nullable, "")
+	require.True(t, claimedByTransition(change.schema, change.Id))
+	change = ApiChange{Id: RequestPropertyEnumValueRemovedId}.WithSchema(nil, nullable, "").WithSchema(nil, nil, "")
+	require.False(t, claimedByTransition(change.schema, change.Id))
+}
+
+// The claimed change goes, and the others pass through.
+func TestDropClaimed(t *testing.T) {
+	nullable := &diff.SchemaDiff{NullableWrappingDiff: &diff.NullableWrappingDiff{NullabilityAdded: true}}
+	claimed := ApiChange{Id: RequestPropertyEnumValueRemovedId}.WithSchema(nil, nullable, "")
+	kept := ApiChange{Id: RequestParameterBecameNullableId}.WithSchema(nil, nullable, "")
+	component := ComponentChange{Id: APIComponentsSecurityComponentOauthUrlUpdatedId}
+
+	result := dropClaimed(Changes{claimed, kept, component})
+
+	require.Len(t, result, 2)
+	require.Equal(t, RequestParameterBecameNullableId, result[0].GetId())
+	require.Equal(t, component, result[1])
 }
diff --git a/data/allof/cycle-through-oneof.yaml b/data/allof/cycle-through-oneof.yaml
new file mode 100644
index 00000000..5d345b25
--- /dev/null
+++ b/data/allof/cycle-through-oneof.yaml
@@ -0,0 +1,72 @@
+openapi: 3.0.0
+info:
+  title: an allOf of an allOf in a cycle through oneOf
+  version: '1'
+paths:
+  /items:
+    get:
+      operationId: listItems
+      responses:
+        '200':
+          content:
+            application/json:
+              schema:
+                required:
+                - pagination
+                - data
+                properties:
+                  pagination:
+                    $ref: '#/components/schemas/Page'
+                  data:
+                    type: array
+                    items:
+                      $ref: '#/components/schemas/Entry'
+components:
+  schemas:
+    Site:
+      allOf:
+      - properties:
+          zones:
+            type: array
+            items:
+              $ref: '#/components/schemas/Zone'
+          currentPeriod:
+            allOf:
+            - $ref: '#/components/schemas/Period'
+    ZoneBase:
+      type: object
+    Period:
+      allOf:
+      - oneOf:
+        - $ref: '#/components/schemas/PeriodZones'
+    Page:
+      type: object
+    PeriodZone:
+      allOf:
+      - $ref: '#/components/schemas/Zone'
+    PeriodZones:
+      properties:
+        zones:
+          type: array
+          items:
+            $ref: '#/components/schemas/PeriodZone'
+    Entry:
+      type: object
+      properties:
+        order:
+          allOf:
+          - $ref: '#/components/schemas/Order'
+    Zone:
+      allOf:
+      - $ref: '#/components/schemas/ZoneBase'
+      - properties:
+          periods:
+            type: array
+            items:
+              $ref: '#/components/schemas/Period'
+    Order:
+      allOf:
+      - properties:
+          site:
+            allOf:
+            - $ref: '#/components/schemas/Site'
diff --git a/data/checker/nullable_wrap_header_property_base.yaml b/data/checker/nullable_wrap_header_property_base.yaml
new file mode 100644
index 00000000..89aca39c
--- /dev/null
+++ b/data/checker/nullable_wrap_header_property_base.yaml
@@ -0,0 +1,34 @@
+openapi: 3.1.0
+info: {title: t, version: "1.0.0"}
+paths:
+  /test:
+    get:
+      operationId: testOp
+      parameters:
+        - name: X-Meta
+          in: header
+          schema:
+            type: object
+            properties:
+              owner:
+                type: object
+                required: [id]
+                properties:
+                  id: {type: string}
+              status:
+                type: string
+                enum: [active, retired]
+        - name: X-Owner
+          in: header
+          schema:
+            type: object
+            required: [id]
+            properties:
+              id: {type: string}
+        - name: X-Status
+          in: header
+          schema:
+            type: string
+            enum: [active, retired]
+      responses:
+        "200": {description: OK}
diff --git a/data/checker/nullable_wrap_header_property_revision.yaml b/data/checker/nullable_wrap_header_property_revision.yaml
new file mode 100644
index 00000000..15b73e69
--- /dev/null
+++ b/data/checker/nullable_wrap_header_property_revision.yaml
@@ -0,0 +1,42 @@
+openapi: 3.1.0
+info: {title: t, version: "1.0.0"}
+paths:
+  /test:
+    get:
+      operationId: testOp
+      parameters:
+        - name: X-Meta
+          in: header
+          schema:
+            type: object
+            properties:
+              owner:
+                oneOf:
+                  - type: "null"
+                  - type: object
+                    required: [id]
+                    properties:
+                      id: {type: string}
+              status:
+                oneOf:
+                  - type: "null"
+                  - type: string
+                    enum: [active, retired]
+        - name: X-Owner
+          in: header
+          schema:
+            oneOf:
+              - type: "null"
+              - type: object
+                required: [id]
+                properties:
+                  id: {type: string}
+        - name: X-Status
+          in: header
+          schema:
+            oneOf:
+              - type: "null"
+              - type: string
+                enum: [active, retired]
+      responses:
+        "200": {description: OK}
diff --git a/data/checker/shared_schema_base.yaml b/data/checker/shared_schema_base.yaml
new file mode 100644
index 00000000..f8959b96
--- /dev/null
+++ b/data/checker/shared_schema_base.yaml
@@ -0,0 +1,28 @@
+openapi: 3.1.0
+info:
+  title: shared schema
+  version: 1.0.0
+paths:
+  /example:
+    get:
+      responses:
+        '200':
+          description: ok
+          content:
+            application/json:
+              schema:
+                $ref: '#/components/schemas/Root'
+components:
+  schemas:
+    Root:
+      type: object
+      properties:
+        left:
+          $ref: '#/components/schemas/Shared'
+        right:
+          $ref: '#/components/schemas/Shared'
+    Shared:
+      type: object
+      properties:
+        id:
+          type: string
diff --git a/data/checker/shared_schema_inner_change_base.yaml b/data/checker/shared_schema_inner_change_base.yaml
new file mode 100644
index 00000000..573301d3
--- /dev/null
+++ b/data/checker/shared_schema_inner_change_base.yaml
@@ -0,0 +1,26 @@
+openapi: 3.1.0
+info:
+  title: a change inside a shared schema
+  version: 1.0.0
+paths:
+  /example:
+    get:
+      responses:
+        '200':
+          description: ok
+          content:
+            application/json:
+              schema:
+                type: object
+                properties:
+                  left:
+                    $ref: '#/components/schemas/Shared'
+                  right:
+                    $ref: '#/components/schemas/Shared'
+components:
+  schemas:
+    Shared:
+      type: object
+      properties:
+        id:
+          type: string
diff --git a/data/checker/shared_schema_inner_change_revision.yaml b/data/checker/shared_schema_inner_change_revision.yaml
new file mode 100644
index 00000000..1ffac1e2
--- /dev/null
+++ b/data/checker/shared_schema_inner_change_revision.yaml
@@ -0,0 +1,26 @@
+openapi: 3.1.0
+info:
+  title: a change inside a shared schema
+  version: 1.0.0
+paths:
+  /example:
+    get:
+      responses:
+        '200':
+          description: ok
+          content:
+            application/json:
+              schema:
+                type: object
+                properties:
+                  left:
+                    $ref: '#/components/schemas/Shared'
+                  right:
+                    $ref: '#/components/schemas/Shared'
+components:
+  schemas:
+    Shared:
+      type: object
+      properties:
+        id:
+          type: integer
diff --git a/data/checker/shared_schema_nested_base.yaml b/data/checker/shared_schema_nested_base.yaml
new file mode 100644
index 00000000..584ed1a4
--- /dev/null
+++ b/data/checker/shared_schema_nested_base.yaml
@@ -0,0 +1,33 @@
+openapi: 3.0.3
+info:
+  title: a shared schema inside another shared schema
+  version: 1.0.0
+paths:
+  /example:
+    get:
+      responses:
+        '200':
+          description: ok
+          content:
+            application/json:
+              schema:
+                type: object
+                properties:
+                  p:
+                    $ref: '#/components/schemas/Outer'
+                  q:
+                    $ref: '#/components/schemas/Outer'
+components:
+  schemas:
+    Outer:
+      type: object
+      properties:
+        a:
+          $ref: '#/components/schemas/Inner'
+        b:
+          $ref: '#/components/schemas/Inner'
+    Inner:
+      type: object
+      properties:
+        id:
+          type: string
diff --git a/data/checker/shared_schema_nested_revision.yaml b/data/checker/shared_schema_nested_revision.yaml
new file mode 100644
index 00000000..b8442191
--- /dev/null
+++ b/data/checker/shared_schema_nested_revision.yaml
@@ -0,0 +1,34 @@
+openapi: 3.0.3
+info:
+  title: a shared schema inside another shared schema
+  version: 1.0.0
+paths:
+  /example:
+    get:
+      responses:
+        '200':
+          description: ok
+          content:
+            application/json:
+              schema:
+                type: object
+                properties:
+                  p:
+                    $ref: '#/components/schemas/Outer'
+                  q:
+                    $ref: '#/components/schemas/Outer'
+components:
+  schemas:
+    Outer:
+      type: object
+      properties:
+        a:
+          $ref: '#/components/schemas/Inner'
+        b:
+          $ref: '#/components/schemas/Inner'
+    Inner:
+      type: object
+      properties:
+        id:
+          type: string
+          pattern: '^[0-9]+$'
diff --git a/data/checker/shared_schema_override_base.yaml b/data/checker/shared_schema_override_base.yaml
new file mode 100644
index 00000000..da2b28e9
--- /dev/null
+++ b/data/checker/shared_schema_override_base.yaml
@@ -0,0 +1,28 @@
+openapi: 3.1.0
+info:
+  title: a component referenced with description overrides
+  version: 1.0.0
+paths:
+  /orders:
+    get:
+      responses:
+        '200':
+          description: ok
+          content:
+            application/json:
+              schema:
+                type: object
+                properties:
+                  billing:
+                    $ref: '#/components/schemas/Address'
+                    description: where the invoice goes
+                  shipping:
+                    $ref: '#/components/schemas/Address'
+                    description: where the parcel goes
+components:
+  schemas:
+    Address:
+      type: object
+      properties:
+        zip:
+          type: string
diff --git a/data/checker/shared_schema_override_revision.yaml b/data/checker/shared_schema_override_revision.yaml
new file mode 100644
index 00000000..edb7b10b
--- /dev/null
+++ b/data/checker/shared_schema_override_revision.yaml
@@ -0,0 +1,29 @@
+openapi: 3.1.0
+info:
+  title: a component referenced with description overrides
+  version: 1.0.0
+paths:
+  /orders:
+    get:
+      responses:
+        '200':
+          description: ok
+          content:
+            application/json:
+              schema:
+                type: object
+                properties:
+                  billing:
+                    $ref: '#/components/schemas/Address'
+                    description: where the invoice goes
+                  shipping:
+                    $ref: '#/components/schemas/Address'
+                    description: where the parcel goes
+components:
+  schemas:
+    Address:
+      type: object
+      properties:
+        zip:
+          type: string
+          pattern: '^[0-9]{5}$'
diff --git a/data/checker/shared_schema_ref_into_component_base.yaml b/data/checker/shared_schema_ref_into_component_base.yaml
new file mode 100644
index 00000000..795613e7
--- /dev/null
+++ b/data/checker/shared_schema_ref_into_component_base.yaml
@@ -0,0 +1,29 @@
+openapi: 3.1.0
+info:
+  title: shared schema reached through a $ref into a component
+  version: 1.0.0
+paths:
+  /example:
+    get:
+      responses:
+        '200':
+          description: ok
+          content:
+            application/json:
+              schema:
+                type: object
+                properties:
+                  left:
+                    $ref: '#/components/schemas/Holder/properties/inner'
+                  right:
+                    $ref: '#/components/schemas/Holder/properties/inner'
+components:
+  schemas:
+    Holder:
+      type: object
+      properties:
+        inner:
+          type: object
+          properties:
+            id:
+              type: string
diff --git a/data/checker/shared_schema_ref_into_component_revision.yaml b/data/checker/shared_schema_ref_into_component_revision.yaml
new file mode 100644
index 00000000..4de61152
--- /dev/null
+++ b/data/checker/shared_schema_ref_into_component_revision.yaml
@@ -0,0 +1,31 @@
+openapi: 3.1.0
+info:
+  title: shared schema reached through a $ref into a component
+  version: 1.0.0
+paths:
+  /example:
+    get:
+      responses:
+        '200':
+          description: ok
+          content:
+            application/json:
+              schema:
+                type: object
+                properties:
+                  left:
+                    $ref: '#/components/schemas/Holder/properties/inner'
+                  right:
+                    $ref: '#/components/schemas/Holder/properties/inner'
+components:
+  schemas:
+    Holder:
+      type: object
+      properties:
+        inner:
+          type: object
+          properties:
+            id:
+              type: string
+            extra:
+              type: string
diff --git a/data/checker/shared_schema_request_required_base.yaml b/data/checker/shared_schema_request_required_base.yaml
new file mode 100644
index 00000000..250cee02
--- /dev/null
+++ b/data/checker/shared_schema_request_required_base.yaml
@@ -0,0 +1,29 @@
+openapi: 3.1.0
+info:
+  title: shared schema
+  version: 1.0.0
+paths:
+  /example:
+    post:
+      requestBody:
+        content:
+          application/json:
+            schema:
+              $ref: '#/components/schemas/Root'
+      responses:
+        '200':
+          description: ok
+components:
+  schemas:
+    Root:
+      type: object
+      properties:
+        left:
+          $ref: '#/components/schemas/Shared'
+        right:
+          $ref: '#/components/schemas/Shared'
+    Shared:
+      type: object
+      properties:
+        id:
+          type: string
diff --git a/data/checker/shared_schema_request_required_revision.yaml b/data/checker/shared_schema_request_required_revision.yaml
new file mode 100644
index 00000000..30ed9837
--- /dev/null
+++ b/data/checker/shared_schema_request_required_revision.yaml
@@ -0,0 +1,31 @@
+openapi: 3.1.0
+info:
+  title: shared schema
+  version: 1.0.0
+paths:
+  /example:
+    post:
+      requestBody:
+        content:
+          application/json:
+            schema:
+              $ref: '#/components/schemas/Root'
+      responses:
+        '200':
+          description: ok
+components:
+  schemas:
+    Root:
+      type: object
+      properties:
+        left:
+          $ref: '#/components/schemas/Shared'
+        right:
+          $ref: '#/components/schemas/Shared'
+    Shared:
+      type: object
+      required:
+        - id
+      properties:
+        id:
+          type: string
diff --git a/data/checker/shared_schema_revision.yaml b/data/checker/shared_schema_revision.yaml
new file mode 100644
index 00000000..6b91d9f7
--- /dev/null
+++ b/data/checker/shared_schema_revision.yaml
@@ -0,0 +1,30 @@
+openapi: 3.1.0
+info:
+  title: shared schema
+  version: 1.0.0
+paths:
+  /example:
+    get:
+      responses:
+        '200':
+          description: ok
+          content:
+            application/json:
+              schema:
+                $ref: '#/components/schemas/Root'
+components:
+  schemas:
+    Root:
+      type: object
+      properties:
+        left:
+          $ref: '#/components/schemas/Shared'
+        right:
+          $ref: '#/components/schemas/Shared'
+    Shared:
+      type: object
+      properties:
+        id:
+          type: string
+        extra:
+          type: string
diff --git a/data/checker/shared_schema_two_parents_base.yaml b/data/checker/shared_schema_two_parents_base.yaml
new file mode 100644
index 00000000..69e1caee
--- /dev/null
+++ b/data/checker/shared_schema_two_parents_base.yaml
@@ -0,0 +1,40 @@
+openapi: 3.1.0
+info:
+  title: shared schema under two parents
+  version: 1.0.0
+paths:
+  /example:
+    get:
+      responses:
+        '200':
+          description: ok
+          content:
+            application/json:
+              schema:
+                type: object
+                properties:
+                  first:
+                    $ref: '#/components/schemas/First'
+                  second:
+                    $ref: '#/components/schemas/Second'
+                  third:
+                    $ref: '#/components/schemas/First'
+                  fourth:
+                    $ref: '#/components/schemas/Second'
+components:
+  schemas:
+    First:
+      type: object
+      properties:
+        shared:
+          $ref: '#/components/schemas/Shared'
+    Second:
+      type: object
+      properties:
+        shared:
+          $ref: '#/components/schemas/Shared'
+    Shared:
+      type: object
+      properties:
+        id:
+          type: string
diff --git a/data/checker/shared_schema_two_parents_revision.yaml b/data/checker/shared_schema_two_parents_revision.yaml
new file mode 100644
index 00000000..84070795
--- /dev/null
+++ b/data/checker/shared_schema_two_parents_revision.yaml
@@ -0,0 +1,43 @@
+openapi: 3.1.0
+info:
+  title: shared schema under two parents
+  version: 1.0.0
+paths:
+  /example:
+    get:
+      responses:
+        '200':
+          description: ok
+          content:
+            application/json:
+              schema:
+                type: object
+                properties:
+                  first:
+                    $ref: '#/components/schemas/First'
+                  second:
+                    $ref: '#/components/schemas/Second'
+                  third:
+                    $ref: '#/components/schemas/First'
+                  fourth:
+                    $ref: '#/components/schemas/Second'
+components:
+  schemas:
+    First:
+      type: object
+      properties:
+        shared:
+          $ref: '#/components/schemas/Shared'
+    Second:
+      type: object
+      properties:
+        shared:
+          $ref: '#/components/schemas/Shared'
+    Shared:
+      type: object
+      properties:
+        id:
+          type: string
+          pattern: '^[0-9]+$'
+        extra:
+          type: string
diff --git a/data/checker/shared_schema_two_properties_base.yaml b/data/checker/shared_schema_two_properties_base.yaml
new file mode 100644
index 00000000..711f1254
--- /dev/null
+++ b/data/checker/shared_schema_two_properties_base.yaml
@@ -0,0 +1,39 @@
+openapi: 3.1.0
+info:
+  title: properties with different meanings that share one schema
+  version: 1.0.0
+paths:
+  /orders:
+    get:
+      responses:
+        '200':
+          description: ok
+          content:
+            application/json:
+              schema:
+                type: object
+                properties:
+                  userId:
+                    $ref: '#/components/schemas/Id'
+                  customerId:
+                    $ref: '#/components/schemas/Id'
+  /accounts:
+    get:
+      responses:
+        '200':
+          description: ok
+          content:
+            application/json:
+              schema:
+                type: object
+                properties:
+                  userId:
+                    $ref: '#/components/schemas/Id'
+                  customerId:
+                    $ref: '#/components/schemas/Id'
+                  ownerId:
+                    $ref: '#/components/schemas/Id'
+components:
+  schemas:
+    Id:
+      type: string
diff --git a/data/checker/shared_schema_two_properties_revision.yaml b/data/checker/shared_schema_two_properties_revision.yaml
new file mode 100644
index 00000000..2c83e6b9
--- /dev/null
+++ b/data/checker/shared_schema_two_properties_revision.yaml
@@ -0,0 +1,40 @@
+openapi: 3.1.0
+info:
+  title: properties with different meanings that share one schema
+  version: 1.0.0
+paths:
+  /orders:
+    get:
+      responses:
+        '200':
+          description: ok
+          content:
+            application/json:
+              schema:
+                type: object
+                properties:
+                  userId:
+                    $ref: '#/components/schemas/Id'
+                  customerId:
+                    $ref: '#/components/schemas/Id'
+  /accounts:
+    get:
+      responses:
+        '200':
+          description: ok
+          content:
+            application/json:
+              schema:
+                type: object
+                properties:
+                  userId:
+                    $ref: '#/components/schemas/Id'
+                  customerId:
+                    $ref: '#/components/schemas/Id'
+                  ownerId:
+                    $ref: '#/components/schemas/Id'
+components:
+  schemas:
+    Id:
+      type: string
+      pattern: '^[0-9]+$'
diff --git a/data/component-name1.yaml b/data/component-name1.yaml
new file mode 100644
index 00000000..19b45bad
--- /dev/null
+++ b/data/component-name1.yaml
@@ -0,0 +1,38 @@
+openapi: 3.1.0
+info:
+  title: component names
+  version: "1"
+paths:
+  /example:
+    get:
+      responses:
+        '200':
+          description: ok
+          content:
+            application/json:
+              schema:
+                type: object
+                properties:
+                  left:
+                    $ref: '#/components/schemas/Shared'
+                  right:
+                    $ref: '#/components/schemas/Shared'
+                  inline:
+                    type: object
+                    properties:
+                      name:
+                        type: string
+                  untouched:
+                    $ref: '#/components/schemas/Untouched'
+components:
+  schemas:
+    Shared:
+      type: object
+      properties:
+        id:
+          type: string
+    Untouched:
+      type: object
+      properties:
+        id:
+          type: string
diff --git a/data/component-name2.yaml b/data/component-name2.yaml
new file mode 100644
index 00000000..6718e1c9
--- /dev/null
+++ b/data/component-name2.yaml
@@ -0,0 +1,42 @@
+openapi: 3.1.0
+info:
+  title: component names
+  version: "1"
+paths:
+  /example:
+    get:
+      responses:
+        '200':
+          description: ok
+          content:
+            application/json:
+              schema:
+                type: object
+                properties:
+                  left:
+                    $ref: '#/components/schemas/Shared'
+                  right:
+                    $ref: '#/components/schemas/Shared'
+                  inline:
+                    type: object
+                    properties:
+                      name:
+                        type: string
+                      nickname:
+                        type: string
+                  untouched:
+                    $ref: '#/components/schemas/Untouched'
+components:
+  schemas:
+    Shared:
+      type: object
+      properties:
+        id:
+          type: string
+        extra:
+          type: string
+    Untouched:
+      type: object
+      properties:
+        id:
+          type: string
diff --git a/data/component-ref-override1.yaml b/data/component-ref-override1.yaml
new file mode 100644
index 00000000..e0ecbe3f
--- /dev/null
+++ b/data/component-ref-override1.yaml
@@ -0,0 +1,32 @@
+openapi: 3.1.0
+info:
+  title: a $ref with a description beside it
+  version: 1.0.0
+paths:
+  /example:
+    get:
+      responses:
+        '200':
+          description: ok
+          content:
+            application/json:
+              schema:
+                type: object
+                properties:
+                  left:
+                    $ref: '#/components/schemas/Shared'
+                    description: the left one
+                  nested:
+                    $ref: '#/components/schemas/Holder/properties/inner'
+components:
+  schemas:
+    Shared:
+      type: object
+      properties:
+        id:
+          type: string
+    Holder:
+      type: object
+      properties:
+        inner:
+          type: string
diff --git a/data/component-ref-override2.yaml b/data/component-ref-override2.yaml
new file mode 100644
index 00000000..c70d16ae
--- /dev/null
+++ b/data/component-ref-override2.yaml
@@ -0,0 +1,35 @@
+openapi: 3.1.0
+info:
+  title: a $ref with a description beside it
+  version: 1.0.0
+paths:
+  /example:
+    get:
+      responses:
+        '200':
+          description: ok
+          content:
+            application/json:
+              schema:
+                type: object
+                properties:
+                  left:
+                    $ref: '#/components/schemas/Shared'
+                    description: the left one
+                  nested:
+                    $ref: '#/components/schemas/Holder/properties/inner'
+components:
+  schemas:
+    Shared:
+      type: object
+      properties:
+        id:
+          type: string
+        extra:
+          type: string
+    Holder:
+      type: object
+      properties:
+        inner:
+          type: string
+          format: uuid
diff --git a/data/component-renamed1.yaml b/data/component-renamed1.yaml
new file mode 100644
index 00000000..a0757a86
--- /dev/null
+++ b/data/component-renamed1.yaml
@@ -0,0 +1,21 @@
+openapi: 3.1.0
+info:
+  title: renamed component
+  version: "1"
+paths:
+  /example:
+    get:
+      responses:
+        '200':
+          description: ok
+          content:
+            application/json:
+              schema:
+                $ref: '#/components/schemas/Old'
+components:
+  schemas:
+    Old:
+      type: object
+      properties:
+        id:
+          type: string
diff --git a/data/component-renamed2.yaml b/data/component-renamed2.yaml
new file mode 100644
index 00000000..bbd4b3ff
--- /dev/null
+++ b/data/component-renamed2.yaml
@@ -0,0 +1,23 @@
+openapi: 3.1.0
+info:
+  title: renamed component
+  version: "1"
+paths:
+  /example:
+    get:
+      responses:
+        '200':
+          description: ok
+          content:
+            application/json:
+              schema:
+                $ref: '#/components/schemas/New'
+components:
+  schemas:
+    New:
+      type: object
+      properties:
+        id:
+          type: string
+        extra:
+          type: string
diff --git a/diff/circular_determinism_test.go b/diff/circular_determinism_test.go
index 9381a72a..111912a6 100644
--- a/diff/circular_determinism_test.go
+++ b/diff/circular_determinism_test.go
@@ -6,6 +6,7 @@ import (
 
 	"github.com/getkin/kin-openapi/openapi3"
 	"github.com/oasdiff/oasdiff/diff"
+	"github.com/oasdiff/oasdiff/load"
 	"github.com/stretchr/testify/require"
 )
 
@@ -117,3 +118,22 @@ func TestCircularSchema_InlineBranchBackToSelf(t *testing.T) {
 	require.Equal(t, []string{"q"}, node.PropertiesDiff.Added)
 	require.Nil(t, node.AnyOfDiff, "the inline branch is unchanged")
 }
+
+// Two separately loaded copies of a spec whose allOf chains run through a
+// cycle are flattened independently, so a flatten that depends on map order
+// makes identical copies differ in some runs
+// (https://github.com/oasdiff/oasdiff/issues/1279).
+func TestFlattenedIdenticalCopies_NoDiff(t *testing.T) {
+	loadCopy := func() *load.SpecInfo {
+		t.Helper()
+		spec, err := load.NewSpecInfo(openapi3.NewLoader(), load.NewSource("../data/allof/cycle-through-oneof.yaml"), load.WithFlattenAllOf())
+		require.NoError(t, err)
+		return spec
+	}
+
+	for range 50 {
+		d, _, err := diff.GetWithOperationsSourcesMap(diff.NewConfig(), loadCopy(), loadCopy())
+		require.NoError(t, err)
+		require.True(t, d.Empty())
+	}
+}
diff --git a/diff/diff.go b/diff/diff.go
index 7d61fb29..e074bcbe 100644
--- a/diff/diff.go
+++ b/diff/diff.go
@@ -147,23 +147,31 @@ func GetPathsDiff(config *Config, s1, s2 []*load.SpecInfo) (*Diff, *OperationsSo
 	return result, &operationsSources, nil
 }
 
-func getPathItem(paths *openapi3.Paths, path string, includePathParams bool) *openapi3.PathItem {
+// pathKey returns the key under which mergedPaths matches path: the path
+// itself, or, when path parameter names are ignored, the path without them.
+func pathKey(path string, includePathParams bool) string {
 	if includePathParams {
-		return paths.Value(path)
+		return path
 	}
-
-	return paths.Find(path)
+	normalized, _, _ := normalizeTemplatedPath(path)
+	return normalized
 }
 
 func mergedPaths(s1 []*load.SpecInfo, includePathParams bool) (*openapi3.Paths, *OperationsSourcesMap, error) {
 	result := openapi3.NewPaths()
+	// Looking each path up in result with Paths.Find would scan every path
+	// added so far, which is quadratic in the number of paths.
+	byKey := map[string]*openapi3.PathItem{}
 	operationsSources := make(OperationsSourcesMap)
 	for _, s := range s1 {
 		for path, pathItem := range s.Spec.Paths.Map() {
 
-			p := getPathItem(result, path, includePathParams)
+			key := pathKey(path, includePathParams)
+			p := byKey[key]
 			if p == nil {
-				result.Set(path, copyPathItem(pathItem))
+				p = copyPathItem(pathItem)
+				result.Set(path, p)
+				byKey[key] = p
 				for _, opItem := range pathItem.Operations() {
 					operationsSources[opItem] = s.Url
 				}
@@ -268,6 +276,8 @@ func getDiff(config *Config, state *state, s1, s2 *openapi3.T) (*Diff, error) {
 
 func getDiffInternal(config *Config, state *state, s1, s2 *openapi3.T) (*Diff, error) {
 
+	state.baseComponents, state.revisionComponents = componentNames(s1), componentNames(s2)
+
 	result := newDiff()
 	var err error
 
diff --git a/diff/list_of_types_diff.go b/diff/list_of_types_diff.go
index 0a940fab..02c90bf8 100644
--- a/diff/list_of_types_diff.go
+++ b/diff/list_of_types_diff.go
@@ -136,44 +136,43 @@ func checkSchemaList(schemas []*openapi3.SchemaRef, source string) *listOfTypesP
 	}
 }
 
-// compareTypePatterns generates the diff between two type patterns
+// compareTypePatterns generates the diff between two type patterns. Types are
+// listed in the order the schema declares them, so the output, and the
+// fingerprint of a change built from it, is the same on every run.
 func compareTypePatterns(base, revision *typePattern) *ListOfTypesDiff {
-	baseTypes := make(map[string]bool)
-	revisionTypes := make(map[string]bool)
-
-	if base != nil {
-		for _, t := range base.Types {
-			baseTypes[t] = true
-		}
+	diff := &ListOfTypesDiff{
+		Added:   typesMissingFrom(revision, base),
+		Deleted: typesMissingFrom(base, revision),
 	}
 
-	if revision != nil {
-		for _, t := range revision.Types {
-			revisionTypes[t] = true
-		}
+	if diff.Empty() {
+		return nil
 	}
 
-	diff := &ListOfTypesDiff{}
+	return diff
+}
 
-	// Find added types
-	for t := range revisionTypes {
-		if !baseTypes[t] {
-			diff.Added = append(diff.Added, t)
-		}
+// typesMissingFrom returns the types of pattern that other does not have, in
+// pattern's order and without repeats.
+func typesMissingFrom(pattern, other *typePattern) []string {
+	if pattern == nil {
+		return nil
 	}
-
-	// Find deleted types
-	for t := range baseTypes {
-		if !revisionTypes[t] {
-			diff.Deleted = append(diff.Deleted, t)
+	exclude := map[string]bool{}
+	if other != nil {
+		for _, t := range other.Types {
+			exclude[t] = true
 		}
 	}
 
-	if diff.Empty() {
-		return nil
+	var result []string
+	for _, t := range pattern.Types {
+		if !exclude[t] {
+			result = append(result, t)
+			exclude[t] = true
+		}
 	}
-
-	return diff
+	return result
 }
 
 // areTypePatternsEqual checks if two type patterns are equivalent
diff --git a/diff/list_of_types_diff_test.go b/diff/list_of_types_diff_test.go
index 56780928..348f2d5b 100644
--- a/diff/list_of_types_diff_test.go
+++ b/diff/list_of_types_diff_test.go
@@ -113,7 +113,7 @@ func TestListOfTypesDiff_ListToSingle(t *testing.T) {
 	valueDiff := schemaDiffs["value"].ListOfTypesDiff
 	require.NotNil(t, valueDiff)
 	require.Empty(t, valueDiff.Added)
-	require.ElementsMatch(t, []string{"number", "boolean"}, valueDiff.Deleted)
+	require.Equal(t, []string{"number", "boolean"}, valueDiff.Deleted)
 	require.False(t, valueDiff.Empty())
 }
 
@@ -137,7 +137,7 @@ func TestListOfTypesDiff_ListToList(t *testing.T) {
 	// Test 'data' property: oneOf[string, integer] -> anyOf[string, number, boolean]
 	dataDiff := schemaDiffs["data"].ListOfTypesDiff
 	require.NotNil(t, dataDiff)
-	require.ElementsMatch(t, []string{"number", "boolean"}, dataDiff.Added)
+	require.Equal(t, []string{"number", "boolean"}, dataDiff.Added)
 	require.Equal(t, []string{"integer"}, dataDiff.Deleted)
 	require.False(t, dataDiff.Empty())
 
@@ -359,3 +359,22 @@ func TestListOfTypesDiff_NoTypeNotSupported(t *testing.T) {
 	anyOfDiff := schemaDiffs["anyOfWithNoType"].ListOfTypesDiff
 	require.Nil(t, anyOfDiff, "anyOf with no-type schema should not be analyzed as list-of-types")
 }
+
+// The types come out in the order the schema declares them on every run, so
+// a change built from them has the same text and fingerprint each time.
+func TestListOfTypesDiff_OrderIsStable(t *testing.T) {
+	loader := openapi3.NewLoader()
+	base, err := loader.LoadFromFile("../data/list-of-types/list-to-list-base.yaml")
+	require.NoError(t, err)
+	revision, err := loader.LoadFromFile("../data/list-of-types/list-to-list-revision.yaml")
+	require.NoError(t, err)
+
+	for range 50 {
+		diffReport, err := diff.Get(diff.NewConfig(), base, revision)
+		require.NoError(t, err)
+		dataDiff := diffReport.PathsDiff.Modified["/api"].OperationsDiff.Modified["GET"].
+			ResponsesDiff.Modified["200"].ContentDiff.MediaTypeModified["application/json"].
+			SchemaDiff.PropertiesDiff.Modified["data"].ListOfTypesDiff
+		require.Equal(t, []string{"number", "boolean"}, dataDiff.Added)
+	}
+}
diff --git a/diff/schema_component_test.go b/diff/schema_component_test.go
new file mode 100644
index 00000000..fc48415f
--- /dev/null
+++ b/diff/schema_component_test.go
@@ -0,0 +1,75 @@
+package diff_test
+
+import (
+	"testing"
+
+	"github.com/getkin/kin-openapi/openapi3"
+	"github.com/oasdiff/oasdiff/diff"
+	"github.com/stretchr/testify/require"
+)
+
+func componentNameDiff(t *testing.T, base, revision string) *diff.SchemaDiff {
+	t.Helper()
+	loader := openapi3.NewLoader()
+	s1, err := loader.LoadFromFile(base)
+	require.NoError(t, err)
+	s2, err := loader.LoadFromFile(revision)
+	require.NoError(t, err)
+	d, err := diff.Get(diff.NewConfig(), s1, s2)
+	require.NoError(t, err)
+	return d.PathsDiff.Modified["/example"].OperationsDiff.Modified["GET"].
+		ResponsesDiff.Modified["200"].ContentDiff.MediaTypeModified["application/json"].SchemaDiff
+}
+
+// A schema reached through a property is named on each side; an inline schema
+// is not.
+func TestSchemaDiff_ComponentName(t *testing.T) {
+	schemaDiff := componentNameDiff(t, "../data/component-name1.yaml", "../data/component-name2.yaml")
+
+	shared := schemaDiff.PropertiesDiff.Modified["left"]
+	require.Equal(t, "Shared", shared.BaseComponent)
+	require.Equal(t, "Shared", shared.RevisionComponent)
+
+	inline := schemaDiff.PropertiesDiff.Modified["inline"]
+	require.Empty(t, inline.BaseComponent)
+	require.Empty(t, inline.RevisionComponent)
+}
+
+// A renamed component names itself on each side.
+func TestSchemaDiff_ComponentNameOfRenamedComponent(t *testing.T) {
+	schemaDiff := componentNameDiff(t, "../data/component-renamed1.yaml", "../data/component-renamed2.yaml")
+
+	require.Equal(t, "Old", schemaDiff.BaseComponent)
+	require.Equal(t, "New", schemaDiff.RevisionComponent)
+}
+
+// The names are context, not a change.
+func TestSchemaDiff_ComponentNameIsNotAChange(t *testing.T) {
+	schemaDiff := componentNameDiff(t, "../data/component-name1.yaml", "../data/component-name2.yaml")
+	require.NotContains(t, schemaDiff.PropertiesDiff.Modified, "untouched")
+
+	loader := openapi3.NewLoader()
+	s1, err := loader.LoadFromFile("../data/component-name1.yaml")
+	require.NoError(t, err)
+	s2, err := loader.LoadFromFile("../data/component-name1.yaml")
+	require.NoError(t, err)
+	d, err := diff.Get(diff.NewConfig(), s1, s2)
+	require.NoError(t, err)
+	require.True(t, d.Empty())
+}
+
+// In OpenAPI 3.1 a description beside a $ref overrides the component's, which
+// the parser applies to a copy of the component, so the copy is named from
+// the $ref. A $ref to a schema inside a component is named after the
+// component.
+func TestSchemaDiff_ComponentNameOfRefWithOverride(t *testing.T) {
+	schemaDiff := componentNameDiff(t, "../data/component-ref-override1.yaml", "../data/component-ref-override2.yaml")
+
+	left := schemaDiff.PropertiesDiff.Modified["left"]
+	require.Equal(t, "Shared", left.BaseComponent)
+	require.Equal(t, "Shared", left.RevisionComponent)
+
+	nested := schemaDiff.PropertiesDiff.Modified["nested"]
+	require.Equal(t, "Holder", nested.BaseComponent)
+	require.Equal(t, "Holder", nested.RevisionComponent)
+}
diff --git a/diff/schema_diff.go b/diff/schema_diff.go
index 7042f5dd..18405b41 100644
--- a/diff/schema_diff.go
+++ b/diff/schema_diff.go
@@ -92,11 +92,24 @@ type SchemaDiff struct {
 	// Base and Revision point to the compared schema objects for reference in checkers
 	Base     *openapi3.Schema `json:"-" yaml:"-"`
 	Revision *openapi3.Schema `json:"-" yaml:"-"`
+
+	// The components.schemas entry each compared schema is, or that its $ref
+	// points into. Empty for a schema written inline: a schema object does not
+	// carry its own name.
+	BaseComponent     string `json:"-" yaml:"-"`
+	RevisionComponent string `json:"-" yaml:"-"`
 }
 
-// Empty indicates whether a change was found in this element
+// Empty indicates whether a change was found in this element. The schema
+// objects and their names are context rather than a change, so they are
+// excluded from the comparison and a diff carrying nothing else is empty.
 func (diff *SchemaDiff) Empty() bool {
-	return diff == nil || *diff == SchemaDiff{Base: diff.Base, Revision: diff.Revision}
+	return diff == nil || *diff == SchemaDiff{
+		Base:              diff.Base,
+		Revision:          diff.Revision,
+		BaseComponent:     diff.BaseComponent,
+		RevisionComponent: diff.RevisionComponent,
+	}
 }
 
 func getSchemaDiffInternal(config *Config, state *state, schema1, schema2 *openapi3.SchemaRef) (*SchemaDiff, error) {
diff --git a/diff/schema_diff_graph.go b/diff/schema_diff_graph.go
index af98d742..d7761454 100644
--- a/diff/schema_diff_graph.go
+++ b/diff/schema_diff_graph.go
@@ -108,12 +108,16 @@ func getSchemaDiffNode(config *Config, state *state, schema1, schema2 *openapi3.
 		return node, nil
 	}
 
-	node := &SchemaDiff{Base: schema1.Value, Revision: schema2.Value}
+	node := &SchemaDiff{}
 	graph.nodes[pair] = node
 	graph.depth++
 	diff, err := getSchemaDiffInternal(config, state, schema1, schema2)
 	if err == nil {
 		*node = *diff
+		// the copy carries the compared schemas; the names come from the
+		// documents, which the comparison itself does not see
+		node.BaseComponent = componentName(state.baseComponents, schema1)
+		node.RevisionComponent = componentName(state.revisionComponents, schema2)
 		graph.candidates[node], err = getCandidates(config, state, node)
 	}
 	graph.depth--
@@ -196,10 +200,12 @@ func (graph *schemaGraph) children(node *SchemaDiff) []*SchemaDiff {
 }
 
 // assignComponents numbers the strongly connected components of the nodes
-// that have none yet (Tarjan). A node only ever links to nodes that exist
-// when it is built, so a node added later cannot join an existing component,
-// and the numbering of the existing nodes stands.
-func (graph *schemaGraph) assignComponents() {
+// reachable from root that have none yet (Tarjan). A node only ever links to
+// nodes that exist when it is built, so a node added later cannot join an
+// existing component, and the numbering of the existing nodes stands. It
+// visits only what root reaches, so its cost is the new nodes rather than the
+// whole graph.
+func (graph *schemaGraph) assignComponents(root *SchemaDiff) {
 	index := map[*SchemaDiff]int{}
 	lowLink := map[*SchemaDiff]int{}
 	onStack := map[*SchemaDiff]bool{}
@@ -237,11 +243,7 @@ func (graph *schemaGraph) assignComponents() {
 			}
 		}
 	}
-	for _, node := range graph.nodes {
-		if _, done := graph.component[node]; !done {
-			visit(node)
-		}
-	}
+	visit(root)
 }
 
 // unroller walks the graph from a node and produces its diff, expanding
@@ -321,10 +323,8 @@ func (u *unroller) cutKey(node *SchemaDiff) string {
 	graph := &u.state.graph
 	component, ok := graph.component[node]
 	if !ok {
-		graph.assignComponents()
-		if component, ok = graph.component[node]; !ok {
-			return ""
-		}
+		graph.assignComponents(node)
+		component = graph.component[node]
 	}
 	var cut []*SchemaDiff
 	for _, ancestor := range u.stack {
diff --git a/diff/state.go b/diff/state.go
index faf8f2ab..bd767855 100644
--- a/diff/state.go
+++ b/diff/state.go
@@ -1,9 +1,49 @@
 package diff
 
+import (
+	"strings"
+
+	"github.com/getkin/kin-openapi/openapi3"
+)
+
 type state struct {
 	graph schemaGraph
+
+	// The name of each document's components.schemas entries.
+	baseComponents     map[*openapi3.Schema]string
+	revisionComponents map[*openapi3.Schema]string
 }
 
 func newState() *state {
 	return &state{graph: newSchemaGraph()}
 }
+
+func componentNames(spec *openapi3.T) map[*openapi3.Schema]string {
+	names := map[*openapi3.Schema]string{}
+	if spec == nil || spec.Components == nil {
+		return names
+	}
+	for name, schemaRef := range spec.Components.Schemas {
+		if schemaRef != nil && schemaRef.Value != nil {
+			names[schemaRef.Value] = name
+		}
+	}
+	return names
+}
+
+// componentName names a compared schema after its components.schemas entry. A
+// $ref with fields beside it, such as an OpenAPI 3.1 description override,
+// resolves to a copy of the entry that names does not hold, so the copy is
+// named from the $ref. A $ref into an entry, rather than to one, is named
+// after the entry it points into.
+func componentName(names map[*openapi3.Schema]string, schema *openapi3.SchemaRef) string {
+	if name, ok := names[schema.Value]; ok {
+		return name
+	}
+	name, ok := strings.CutPrefix(schema.Ref, "#/components/schemas/")
+	if !ok {
+		return ""
+	}
+	name, _, _ = strings.Cut(name, "/")
+	return name
+}
diff --git a/docs/BREAKING-CHANGES.md b/docs/BREAKING-CHANGES.md
index a29b3895..4d44b5a5 100644
--- a/docs/BREAKING-CHANGES.md
+++ b/docs/BREAKING-CHANGES.md
@@ -114,6 +114,44 @@ See [Version Bumps and Breaking Changes](VERSIONING.md).
 A schema can allow `null` in three equivalent ways, and whether a nullability change is breaking depends on whether it appears in a request or a response.
 See [Nullability Changes](NULLABILITY.md).
 
+## Schemas Used in Several Places
+
+A schema referenced from more than one property of the same payload is reported once per check, at one of the properties that reach it. The finding names the shared schema and lists the other properties the change is at:
+
+```
+the `customerId` response's property pattern `^[0-9]+$` was added for the status `200` (shared schema: `Id`, also at `userId`)
+```
+
+So the change is under `components/schemas/Id` and it affects both properties: `customerId` and `userId`. The same comparison always reports the change at the same property.
+
+The text lists up to three properties and counts the rest. When shared schemas are nested, every combination counts. Say `Inner` has a property `id`, `Outer` references `Inner` from its properties `a` and `b`, and the payload references `Outer` from its properties `p` and `q`. A pattern added to `id` is at four properties, `p/a/id`, `q/a/id`, `p/b/id` and `q/b/id`:
+
+```
+the `p/a/id` response's property pattern `^[0-9]+$` was added for the status `200` (shared schema: `Inner`, also at `q/a/id`, `p/b/id` and 1 more)
+```
+
+JSON and YAML output carry the same list and the full count:
+
+```json
+"sharedSchema": {
+  "name": "Inner",
+  "properties": ["p/a/id", "q/a/id", "p/b/id"],
+  "count": 4
+}
+```
+
+Why one finding: the number of properties a change is at multiplies with each level of nesting. In the Microsoft Graph API description (v1.0, from the APIs.guru directory), a single schema is reached from 164,769 properties of one request or response body. A finding per property would make the changelog impossible to read and the comparison slow, so oasdiff reports the change once and counts the rest.
+
+When shared schemas are nested, the finding names the one closest to the change: a change to `id` names `Inner`, and a property added to `Outer` names `Outer`.
+
+The shared schema does not change the change's fingerprint, which is computed from its arguments and not from its text.
+
+Three things stay separate, and each still gets its own line:
+
+- **Each check.** Every check reports on its own, so a shared schema that both added a property and gained a `pattern` produces one `response-optional-property-added` and one `response-property-pattern-added`.
+- **Each change.** Two properties added to the same shared schema are two changes, both reported at the same property.
+- **Each operation.** An operation is a separate contract, so an operation that reaches the same changed schema reports it too.
+
 ## Ignoring Specific Breaking Changes
 Sometimes, you want to allow certain breaking changes, for example, when your spec and service are out-of-sync and you need to correct the spec.  
 Oasdiff allows you define breaking changes that you want to ignore in a configuration file.  
diff --git a/docs/DEPRECATION.md b/docs/DEPRECATION.md
index 27f9acf4..416d32d9 100644
--- a/docs/DEPRECATION.md
+++ b/docs/DEPRECATION.md
@@ -52,4 +52,6 @@ Notes:
 
 ## Supported Resources for Deprecation
 OpenAPI 3 supports the `deprecation` field for `Operations`, `Parameters`, `Headers` and `Schemas`.  
-Oasdiff currently supports deprecation for `Operations`, `Parameters` and `Properties` (in request and response bodies).
+Oasdiff currently supports the full deprecation process described above for `Operations` and `Parameters`: once deprecated (and past the sunset date, if one is set), they can be removed without a breaking change.
+
+For `Properties` (in request and response bodies), oasdiff detects deprecation and checks the sunset date, but removing a deprecated property is still reported the same way as removing any other property (for example, `response-required-property-removed`). Support for removing deprecated properties is tracked in [#858](https://github.com/oasdiff/oasdiff/issues/858).
diff --git a/docs/FINGERPRINT.md b/docs/FINGERPRINT.md
index 3ec6bdce..b65e9737 100644
--- a/docs/FINGERPRINT.md
+++ b/docs/FINGERPRINT.md
@@ -7,10 +7,10 @@ Each changelog entry reported by oasdiff includes a `fingerprint` — a short, s
 A fingerprint is a 12-character hex string computed as:
 
 ```
-SHA256("{id}:{operation}:{path}:{text}")[:12]
+SHA256("{id}:{operation}:{path}:{args}")[:12]
 ```
 
-Where `id` is the rule ID (e.g. `response-success-status-removed`), `operation` is the HTTP method, `path` is the API path, and `text` is the human-readable change description.
+Where `id` is the rule ID (e.g. `response-success-status-removed`), `operation` is the HTTP method, `path` is the API path, and `args` are the values the change's message is built from, joined by `;`. The rendered text is not an input, so a change keeps its fingerprint when its message is reworded or translated.
 
 ## Why it's useful
 
@@ -20,6 +20,17 @@ The fingerprint is **stable across commits** — the same breaking change in a P
 - **Deduplicate changes** when comparing results from multiple runs
 - **Reference specific changes** in external systems (CI, review tools, audit logs) without storing the full change text
 
+## When the base changes
+
+A fingerprint stays the same as long as the base spec does. When the base changes, for example when a pull request is updated from a `main` that has moved on, the same change can get a new fingerprint, and a review decision stored against the old one no longer matches:
+
+- **Arguments taken from the base.** Some messages name a value from the base spec. A type change reads `changed from integer to string`, so if the base type changes, the fingerprint does too, although the pull request still changes the type to `string`.
+- **Positions.** A `oneOf`, `anyOf` or `allOf` branch that is not a `$ref` is named by its position, as in `oneOf[subschema #4]`. If the base gains a branch before it, a change in that branch gets a new path.
+- **Renames.** If the base renames an API path or a property, every change below it gets a new fingerprint.
+- **Schemas used by several properties.** A change in such a schema is reported at the first property in alphabetical order. If the base gains a property that sorts earlier and uses the same schema, the change is reported there instead.
+
+In each case the change returns to unreviewed rather than keeping a decision that may no longer apply.
+
 ## Output formats
 
 Fingerprints appear in JSON and YAML output:
diff --git a/flatten/allof/merge_allof.go b/flatten/allof/merge_allof.go
index 827cb198..c740faf6 100644
--- a/flatten/allof/merge_allof.go
+++ b/flatten/allof/merge_allof.go
@@ -77,6 +77,10 @@ type state struct {
 	// after mergeInternal is executed, circularAllOf contains all SchemaRefs which have circular allof.
 	circularAllOf openapi3.SchemaRefs
 
+	// pendingAllOf holds the results in circularAllOf whose allOf
+	// mergeCircular has not flattened yet.
+	pendingAllOf map[*openapi3.Schema]*openapi3.SchemaRef
+
 	// flattening tracks input schemas currently being processed by
 	// flattenSchemas, mapping each to the result Value being populated
 	// for that call. Re-entry with an in-flight schema short-circuits
@@ -108,6 +112,7 @@ func newState() *state {
 		mergedSchemas: map[*openapi3.Schema]*openapi3.Schema{},
 		refs:          map[string]bool{},
 		circularAllOf: openapi3.SchemaRefs{},
+		pendingAllOf:  map[*openapi3.Schema]*openapi3.SchemaRef{},
 		flattening:    map[*openapi3.Schema]*openapi3.Schema{},
 		replaced:      map[*openapi3.Schema]*openapi3.Schema{},
 		hints:         map[*openapi3.Schema]string{},
@@ -142,6 +147,23 @@ func mergeCircular(state *state) error {
 }
 
 func mergeCircularAllOf(state *state, baseSchemaRef *openapi3.SchemaRef) error {
+	if _, ok := state.pendingAllOf[baseSchemaRef.Value]; !ok {
+		return nil
+	}
+	delete(state.pendingAllOf, baseSchemaRef.Value)
+
+	// flattenSchemas reads only the top-level keywords of its inputs, so a
+	// subschema whose own allOf is still pending is flattened first. Otherwise
+	// the result depends on the order the sets were found in, which follows
+	// the order of properties in a map.
+	for _, subschema := range baseSchemaRef.Value.AllOf {
+		if pending, ok := state.pendingAllOf[subschema.Value]; ok {
+			if err := mergeCircularAllOf(state, pending); err != nil {
+				return err
+			}
+		}
+	}
+
 	allOfCopy := make(openapi3.SchemaRefs, len(baseSchemaRef.Value.AllOf))
 	copy(allOfCopy, baseSchemaRef.Value.AllOf)
 
@@ -353,6 +375,7 @@ func mergeInternal(state *state, base *openapi3.SchemaRef) (*openapi3.SchemaRef,
 	updateRefs(state, base.Value.AllOf)
 	if isAllOfCircular(state, base.Value.AllOf) {
 		state.circularAllOf = append(state.circularAllOf, result)
+		state.pendingAllOf[result.Value] = result
 		result.Value.AllOf = allOf
 		return result, nil
 	}
diff --git a/flatten/allof/merge_allof_spec_test.go b/flatten/allof/merge_allof_spec_test.go
index 0d6e58ea..8bf636e7 100644
--- a/flatten/allof/merge_allof_spec_test.go
+++ b/flatten/allof/merge_allof_spec_test.go
@@ -1,6 +1,7 @@
 package allof_test
 
 import (
+	"encoding/json"
 	"testing"
 
 	"github.com/getkin/kin-openapi/openapi3"
@@ -213,3 +214,26 @@ func TestMergeSpec_RefsKeepSharingOneObject(t *testing.T) {
 	require.Same(t, node, node.Properties["next"].Value)
 	require.Same(t, leaf, node.Properties["leaf"].Value)
 }
+
+// PeriodZone's allOf references Zone, whose own allOf is merged in the same
+// pass. Zone must be merged first whichever order the properties are visited
+// in, or PeriodZone merges from Zone's still unmerged value and comes out
+// empty in some runs (https://github.com/oasdiff/oasdiff/issues/1279).
+func TestMergeSpec_AllOfOfAnAllOfIsMergedInAnyOrder(t *testing.T) {
+	var first []byte
+	for range 50 {
+		spec, err := load.NewSpecInfo(openapi3.NewLoader(), load.NewSource("../../data/allof/cycle-through-oneof.yaml"), load.WithFlattenAllOf())
+		require.NoError(t, err)
+
+		periodZone := spec.Spec.Components.Schemas["PeriodZone"].Value
+		require.True(t, periodZone.Type.Is("object"))
+		require.Contains(t, periodZone.Properties, "periods")
+
+		out, err := json.Marshal(spec.Spec)
+		require.NoError(t, err)
+		if first == nil {
+			first = out
+		}
+		require.Equal(t, string(first), string(out))
+	}
+}
diff --git a/formatters/changes.go b/formatters/changes.go
index a644c4ad..2988e8da 100644
--- a/formatters/changes.go
+++ b/formatters/changes.go
@@ -5,20 +5,21 @@ import (
 )
 
 type Change struct {
-	Id             string          `json:"id,omitempty" yaml:"id,omitempty"`
-	Text           string          `json:"text,omitempty" yaml:"text,omitempty"`
-	Comment        string          `json:"comment,omitempty" yaml:"comment,omitempty"`
-	Disclaimers    []string        `json:"disclaimers,omitempty" yaml:"disclaimers,omitempty"`
-	Level          checker.Level   `json:"level" yaml:"level"`
-	Operation      string          `json:"operation,omitempty" yaml:"operation,omitempty"`
-	OperationId    string          `json:"operationId,omitempty" yaml:"operationId,omitempty"`
-	Path           string          `json:"path,omitempty" yaml:"path,omitempty"`
-	Section        string          `json:"section,omitempty" yaml:"section,omitempty"`
-	IsBreaking     bool            `json:"-" yaml:"-"`
-	Attributes     map[string]any  `json:"attributes,omitempty" yaml:"attributes,omitempty"`
-	BaseSource     *checker.Source `json:"baseSource,omitempty" yaml:"baseSource,omitempty"`
-	RevisionSource *checker.Source `json:"revisionSource,omitempty" yaml:"revisionSource,omitempty"`
-	Fingerprint    string          `json:"fingerprint,omitempty" yaml:"fingerprint,omitempty"`
+	Id             string                `json:"id,omitempty" yaml:"id,omitempty"`
+	Text           string                `json:"text,omitempty" yaml:"text,omitempty"`
+	Comment        string                `json:"comment,omitempty" yaml:"comment,omitempty"`
+	Disclaimers    []string              `json:"disclaimers,omitempty" yaml:"disclaimers,omitempty"`
+	SharedSchema   *checker.SharedSchema `json:"sharedSchema,omitempty" yaml:"sharedSchema,omitempty"`
+	Level          checker.Level         `json:"level" yaml:"level"`
+	Operation      string                `json:"operation,omitempty" yaml:"operation,omitempty"`
+	OperationId    string                `json:"operationId,omitempty" yaml:"operationId,omitempty"`
+	Path           string                `json:"path,omitempty" yaml:"path,omitempty"`
+	Section        string                `json:"section,omitempty" yaml:"section,omitempty"`
+	IsBreaking     bool                  `json:"-" yaml:"-"`
+	Attributes     map[string]any        `json:"attributes,omitempty" yaml:"attributes,omitempty"`
+	BaseSource     *checker.Source       `json:"baseSource,omitempty" yaml:"baseSource,omitempty"`
+	RevisionSource *checker.Source       `json:"revisionSource,omitempty" yaml:"revisionSource,omitempty"`
+	Fingerprint    string                `json:"fingerprint,omitempty" yaml:"fingerprint,omitempty"`
 }
 
 // disclaimerNames renders disclaimers for output. The name is the stable form:
@@ -57,6 +58,9 @@ func NewChanges(originalChanges checker.Changes, l checker.Localizer) Changes {
 			RevisionSource: change.GetRevisionSource(),
 			Fingerprint:    checker.Fingerprint(change),
 		}
+		if apiChange, ok := change.(checker.ApiChange); ok {
+			changes[i].SharedSchema = apiChange.GetSharedSchema()
+		}
 	}
 	return changes
 }
diff --git a/formatters/changes_test.go b/formatters/changes_test.go
index 7669817d..1618c49b 100644
--- a/formatters/changes_test.go
+++ b/formatters/changes_test.go
@@ -4,6 +4,7 @@ import (
 	"testing"
 
 	"github.com/oasdiff/oasdiff/checker"
+	"github.com/oasdiff/oasdiff/checker/location"
 	"github.com/oasdiff/oasdiff/formatters"
 	"github.com/oasdiff/oasdiff/load"
 	"github.com/stretchr/testify/require"
@@ -81,14 +82,14 @@ func TestNewChanges_FingerprintIndependentOfSourceLocation(t *testing.T) {
 		Id: "change_id", Level: checker.ERR, Operation: "GET", Path: "/u",
 		Source: &load.Source{}, Args: []any{"p"},
 		CommonChange: checker.CommonChange{
-			BaseSource: checker.NewSource("base.yaml", 10, 5),
+			BaseSource: location.NewSource("base.yaml", 10, 5),
 		},
 	})
 	b := fingerprintOf(checker.ApiChange{
 		Id: "change_id", Level: checker.ERR, Operation: "GET", Path: "/u",
 		Source: &load.Source{}, Args: []any{"p"},
 		CommonChange: checker.CommonChange{
-			BaseSource: checker.NewSource("base.yaml", 99, 5),
+			BaseSource: location.NewSource("base.yaml", 99, 5),
 		},
 	})
 	require.Equal(t, a, b)
@@ -102,3 +103,24 @@ func TestNewChanges_FingerprintNoArgs(t *testing.T) {
 	})
 	require.Len(t, got, 12)
 }
+
+// A consumer gets every property a shared-schema change is at as a field,
+// without parsing the text.
+func TestNewChanges_SharedSchema(t *testing.T) {
+	shared := &checker.SharedSchema{Name: "Id", Properties: []string{"customerId", "userId"}}
+	change := checker.ApiChange{Id: "change_id", Level: checker.INFO, Operation: "GET", Path: "/orders", Source: &load.Source{}}
+
+	changes := formatters.NewChanges(checker.Changes{change.WithSharedSchema(shared), change}, MockLocalizer)
+
+	require.Equal(t, shared, changes[0].SharedSchema)
+	require.Nil(t, changes[1].SharedSchema)
+}
+
+// The shared schema is context for the reader, not part of the change's
+// identity, so attaching it leaves stored approvals matching.
+func TestNewChanges_SharedSchemaKeepsFingerprint(t *testing.T) {
+	change := checker.ApiChange{Id: "change_id", Level: checker.INFO, Operation: "GET", Path: "/orders", Source: &load.Source{}, Args: []any{"customerId"}}
+	shared := &checker.SharedSchema{Name: "Id", Properties: []string{"customerId", "userId"}}
+
+	require.Equal(t, fingerprintOf(change), fingerprintOf(change.WithSharedSchema(shared)))
+}
diff --git a/formatters/format_json_test.go b/formatters/format_json_test.go
index 8798152d..09f4da0a 100644
--- a/formatters/format_json_test.go
+++ b/formatters/format_json_test.go
@@ -4,6 +4,7 @@ import (
 	"testing"
 
 	"github.com/oasdiff/oasdiff/checker"
+	"github.com/oasdiff/oasdiff/checker/location"
 	"github.com/oasdiff/oasdiff/formatters"
 	"github.com/oasdiff/oasdiff/load"
 	"github.com/stretchr/testify/require"
@@ -113,8 +114,8 @@ func TestJsonFormatter_RenderChangelog_WithSources(t *testing.T) {
 			Path:      "/test",
 			Source:    &load.Source{}, // Need this to avoid nil pointer dereference
 			CommonChange: checker.CommonChange{
-				BaseSource:     checker.NewSource("base.yaml", 10, 5),
-				RevisionSource: checker.NewEmptySource(), // Empty - API was removed
+				BaseSource:     location.NewSource("base.yaml", 10, 5),
+				RevisionSource: location.NewEmptySource(), // Empty - API was removed
 			},
 		},
 	}
diff --git a/formatters/format_yaml_test.go b/formatters/format_yaml_test.go
index 58da5616..98b1372f 100644
--- a/formatters/format_yaml_test.go
+++ b/formatters/format_yaml_test.go
@@ -5,6 +5,7 @@ import (
 	"testing"
 
 	"github.com/oasdiff/oasdiff/checker"
+	"github.com/oasdiff/oasdiff/checker/location"
 	"github.com/oasdiff/oasdiff/formatters"
 	"github.com/oasdiff/oasdiff/load"
 	"github.com/stretchr/testify/require"
@@ -104,8 +105,8 @@ func TestYamlFormatter_RenderChangelog_WithSources(t *testing.T) {
 			Path:      "/api/test",
 			Source:    &load.Source{}, // Need this to avoid nil pointer dereference
 			CommonChange: checker.CommonChange{
-				BaseSource:     checker.NewSource("base.yaml", 10, 5),
-				RevisionSource: checker.NewSource("revision.yaml", 12, 7),
+				BaseSource:     location.NewSource("base.yaml", 10, 5),
+				RevisionSource: location.NewSource("revision.yaml", 12, 7),
 			},
 		},
 	}
diff --git a/internal/schema_test.go b/internal/schema_test.go
index 3e5a5dc5..a6a98d02 100644
--- a/internal/schema_test.go
+++ b/internal/schema_test.go
@@ -34,6 +34,11 @@ var schemaSamples = []struct {
 		"a change under an unflattened allOf",
 		"oasdiff changelog ../data/checker/disclaimer_allof_base.yaml ../data/checker/disclaimer_allof_revision.yaml --format json",
 	},
+	{
+		// the only source of "sharedSchema"
+		"a schema several properties reach",
+		"oasdiff changelog ../data/checker/shared_schema_two_properties_base.yaml ../data/checker/shared_schema_two_properties_revision.yaml --format json",
+	},
 }
 
 // The schema printed by "oasdiff schema" must accept the real "--format json"
UPSTREAM_PATCH
