#!/bin/bash
# Control (must score 0): upstream up to v1.33.1-rc.1 (6de374d9): shared-subgraph dedup, component names, header-property claims, media-type sort and flatten determinism, but no shared-schema detail/sharedSchema field, list-of-types order or date/time format rule.
set -euo pipefail
cd "${REPO:-/workspace/repo}"
git apply --whitespace=nowarn <<'CONTROL_PATCH'
diff --git a/checker/api_change.go b/checker/api_change.go
index 203ee87d..db6943e8 100644
--- a/checker/api_change.go
+++ b/checker/api_change.go
@@ -26,10 +26,10 @@ type ApiChange struct {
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
 
 	// guards holds the document states observed at the change's location
 	// (a readOnly or writeOnly property). capByGuards derives the level
@@ -62,12 +62,10 @@ func NewApiChange(id string, config *Config, args []any, comment string, operati
 	}
 }
 
-// WithSchema returns a copy of the ApiChange with claimed set: the change is
-// claimed when a recognized transition at the given schema node (the node the
-// change was computed from) claims the change's rule (see
-// transition_claims.go). The node itself is not retained.
+// WithSchema returns a copy of the ApiChange that records the schema node the
+// change was computed from. A later call replaces it.
 func (a ApiChange) WithSchema(schemaDiff *diff.SchemaDiff) ApiChange {
-	a.claimed = claimedByTransition(schemaDiff, a.Id)
+	a.schema = schemaDiff
 	return a
 }
 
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
index 0d7e932e..01fc16e0 100644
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
+				).WithSchema(parent).WithDisclaimers(allOfDisclaimers(underAllOf, nil)).WithSources(baseSource, revisionSource))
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
index 04ebb435..9cda88ad 100644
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
+			).WithSchema(p.paramDiff.SchemaDiff).WithSources(baseSource, revisionSource))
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
+				).WithSchema(propertyDiff).WithSources(propBaseSource, propRevisionSource))
 			})
 	})
 	return result
diff --git a/checker/check_request_header_property_became_required.go b/checker/check_request_header_property_became_required.go
index f44ddbc9..4f925d3b 100644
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
+				).WithSchema(p.paramDiff.SchemaDiff).WithSources(baseSource, revisionSource))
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
+					).WithSchema(propertyDiff).WithSources(propBaseSource, propRevisionSource))
 				}
 			})
 	})
diff --git a/checker/check_request_parameter_became_enum.go b/checker/check_request_parameter_became_enum.go
index c5ea2994..6812565f 100644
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
diff --git a/checker/check_request_parameter_became_nullable.go b/checker/check_request_parameter_became_nullable.go
index 839135ab..b4938e89 100644
--- a/checker/check_request_parameter_became_nullable.go
+++ b/checker/check_request_parameter_became_nullable.go
@@ -1,6 +1,8 @@
 package checker
 
 import (
+	"github.com/oasdiff/oasdiff/checker/location"
+	"github.com/oasdiff/oasdiff/checker/schemawalk"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -19,7 +21,7 @@ func RequestParameterBecameNullableCheck(diffReport *diff.Diff, operationsSource
 		}
 
 		if id := nullabilityChangeId(p.paramDiff.SchemaDiff, RequestParameterBecameNullableId, RequestParameterBecameNotNullableId); id != "" {
-			baseSource, revisionSource := SchemaFieldSources(operationsSources, p.opInfo.methodDiff, p.paramDiff.SchemaDiff, "nullable")
+			baseSource, revisionSource := location.SchemaFieldSources(operationsSources, p.opInfo.methodDiff, p.paramDiff.SchemaDiff, "nullable")
 			result = append(result, p.opInfo.NewApiChange(
 				id,
 				[]any{p.location, p.name},
@@ -27,17 +29,17 @@ func RequestParameterBecameNullableCheck(diffReport *diff.Diff, operationsSource
 			).WithSchema(p.paramDiff.SchemaDiff).WithSources(baseSource, revisionSource))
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
 					).WithSchema(propertyDiff).WithSources(baseSource, revisionSource))
 				}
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
index 90f219f1..0b4a1b1c 100644
--- a/checker/check_request_parameter_enum_value_updated.go
+++ b/checker/check_request_parameter_enum_value_updated.go
@@ -3,6 +3,8 @@ package checker
 import (
 	"fmt"
 
+	"github.com/oasdiff/oasdiff/checker/location"
+	"github.com/oasdiff/oasdiff/checker/schemawalk"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -29,7 +31,7 @@ func RequestParameterEnumValueUpdatedCheck(diffReport *diff.Diff, operationsSour
 			func(enumVal any) []any { return []any{enumVal, p.location, p.name} },
 		)...)
 
-		checkModifiedPropertiesDiff(
+		schemawalk.ModifiedProperties(
 			p.paramDiff.SchemaDiff,
 			func(propertyPath string, propertyName string, propertyDiff *diff.SchemaDiff, parent *diff.SchemaDiff) {
 				result = append(result, checkParameterEnumDiff(
@@ -39,7 +41,7 @@ func RequestParameterEnumValueUpdatedCheck(diffReport *diff.Diff, operationsSour
 					RequestParameterPropertyEnumValueRemovedId,
 					RequestParameterPropertyEnumValueAddedId,
 					func(enumVal any) []any {
-						return []any{enumVal, propertyFullName(propertyPath, propertyName), p.location, p.name}
+						return []any{enumVal, schemawalk.PropertyFullName(propertyPath, propertyName), p.location, p.name}
 					},
 				)...)
 			})
@@ -60,7 +62,7 @@ func checkParameterEnumDiff(
 	}
 
 	for _, enumVal := range enumDiff.Deleted {
-		baseSource, revisionSource := SchemaDeletedItemSources(opInfo.operationsSources, opInfo.methodDiff, schemaDiff, "enum", fmt.Sprintf("%v", enumVal))
+		baseSource, revisionSource := location.SchemaDeletedItemSources(opInfo.operationsSources, opInfo.methodDiff, schemaDiff, "enum", fmt.Sprintf("%v", enumVal))
 		result = append(result, opInfo.NewApiChange(
 			removedId,
 			makeArgs(enumVal),
@@ -69,7 +71,7 @@ func checkParameterEnumDiff(
 	}
 
 	for _, enumVal := range enumDiff.Added {
-		baseSource, revisionSource := SchemaAddedItemSources(opInfo.operationsSources, opInfo.methodDiff, schemaDiff, "enum", fmt.Sprintf("%v", enumVal))
+		baseSource, revisionSource := location.SchemaAddedItemSources(opInfo.operationsSources, opInfo.methodDiff, schemaDiff, "enum", fmt.Sprintf("%v", enumVal))
 		result = append(result, opInfo.NewApiChange(
 			addedId,
 			makeArgs(enumVal),
diff --git a/checker/check_request_parameter_list_of_types_changed.go b/checker/check_request_parameter_list_of_types_changed.go
index 7b39ae1a..ed582b9a 100644
--- a/checker/check_request_parameter_list_of_types_changed.go
+++ b/checker/check_request_parameter_list_of_types_changed.go
@@ -1,6 +1,7 @@
 package checker
 
 import (
+	"github.com/oasdiff/oasdiff/checker/schemawalk"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -29,7 +30,7 @@ func RequestParameterListOfTypesChangedCheck(diffReport *diff.Diff, operationsSo
 
 		// Check parameter properties
 		if p.paramDiff.SchemaDiff != nil {
-			checkModifiedPropertiesDiff(
+			schemawalk.ModifiedProperties(
 				p.paramDiff.SchemaDiff,
 				func(propertyPath string, propertyName string, propertyDiff *diff.SchemaDiff, parent *diff.SchemaDiff) {
 					changes := checkParameterPropertyListOfTypesChange(
diff --git a/checker/check_request_parameter_pattern_added_or_changed.go b/checker/check_request_parameter_pattern_added_or_changed.go
index 4ba6aef2..9aa5ca82 100644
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
index 56642a85..614017a9 100644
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
@@ -143,11 +145,11 @@ func RequestParameterTypeChangedCheck(diffReport *diff.Diff, operationsSources *
 			).WithSchema(schemaDiff).WithSources(baseSource, revisionSource))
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
@@ -158,7 +160,7 @@ func RequestParameterTypeChangedCheck(diffReport *diff.Diff, operationsSources *
 
 					result = append(result, p.opInfo.NewApiChange(
 						id,
-						[]any{p.location, p.name, getTypeFormatDimension(schemaDiff), propertyFullName(propertyPath, propertyName), getBaseTypeFormat(schemaDiff), getRevisionTypeFormat(schemaDiff)},
+						[]any{p.location, p.name, getTypeFormatDimension(schemaDiff), schemawalk.PropertyFullName(propertyPath, propertyName), getBaseTypeFormat(schemaDiff), getRevisionTypeFormat(schemaDiff)},
 						comment,
 					).WithSchema(schemaDiff).WithSources(propBaseSource, propRevisionSource))
 				}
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
index 68347c58..6dfe1360 100644
--- a/checker/check_request_property_required_updated.go
+++ b/checker/check_request_property_required_updated.go
@@ -1,6 +1,8 @@
 package checker
 
 import (
+	"github.com/oasdiff/oasdiff/checker/location"
+	"github.com/oasdiff/oasdiff/checker/schemawalk"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -22,8 +24,8 @@ func RequestPropertyRequiredUpdatedCheck(diffReport *diff.Diff, operationsSource
 				if !changedRequiredPropertyRelevant(schemaDiff, changedRequiredPropertyName) {
 					continue
 				}
-				srcBase, srcRevision := SchemaAddedItemSources(operationsSources, info.operationItem, schemaDiff, "required", changedRequiredPropertyName)
-				args := []any{propertyFullName(propertyPath, propertyFullName(propertyName, changedRequiredPropertyName))}
+				srcBase, srcRevision := location.SchemaAddedItemSources(operationsSources, info.operationItem, schemaDiff, "required", changedRequiredPropertyName)
+				args := []any{schemawalk.PropertyFullName(propertyPath, schemawalk.PropertyFullName(propertyName, changedRequiredPropertyName))}
 				if schemaDiff.Revision.Properties[changedRequiredPropertyName].Value.Default == nil {
 					result = append(result, info.newChange(RequestPropertyBecameRequiredId, args, "").
 						WithSources(srcBase, srcRevision))
@@ -41,8 +43,8 @@ func RequestPropertyRequiredUpdatedCheck(diffReport *diff.Diff, operationsSource
 				if !changedRequiredPropertyRelevant(schemaDiff, changedRequiredPropertyName) {
 					continue
 				}
-				srcBase, srcRevision := SchemaDeletedItemSources(operationsSources, info.operationItem, schemaDiff, "required", changedRequiredPropertyName)
-				args := []any{propertyFullName(propertyPath, propertyFullName(propertyName, changedRequiredPropertyName))}
+				srcBase, srcRevision := location.SchemaDeletedItemSources(operationsSources, info.operationItem, schemaDiff, "required", changedRequiredPropertyName)
+				args := []any{schemawalk.PropertyFullName(propertyPath, schemawalk.PropertyFullName(propertyName, changedRequiredPropertyName))}
 				result = append(result, info.newChange(RequestPropertyBecameOptionalId, args, "").
 					WithSources(srcBase, srcRevision))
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
index d108b855..7819c8d5 100644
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
 				).WithSchema(parent).WithDisclaimers(allOfDisclaimers(underAllOf, nil)).WithSources(baseSource, nil))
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
index cce79ad7..707bca89 100644
--- a/checker/check_response_header_type_changed.go
+++ b/checker/check_response_header_type_changed.go
@@ -1,6 +1,7 @@
 package checker
 
 import (
+	"github.com/oasdiff/oasdiff/checker/location"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -51,7 +52,7 @@ func ResponseHeaderTypeChangedCheck(diffReport *diff.Diff, operationsSources *di
 		id, comment := responseTypeChangeId(typeDiff, formatDiff, false, ResponseHeaderTypeCompatibleCommentId, schemaDiff,
 			ResponseHeaderTypeSpecializedId, ResponseHeaderTypeCompatibleId, ResponseHeaderTypeGeneralizedId, ResponseHeaderTypeChangedId)
 
-		baseSource, revisionSource := headerSources(operationsSources, h.opInfo.methodDiff, h.responseDiff, h.name)
+		baseSource, revisionSource := location.HeaderSources(operationsSources, h.opInfo.methodDiff, h.responseDiff, h.name)
 		result = append(result, h.opInfo.NewApiChange(
 			id,
 			[]any{h.name, getTypeFormatDimension(schemaDiff), getBaseTypeFormat(schemaDiff), getRevisionTypeFormat(schemaDiff), h.responseStatus},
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
index 45954ec7..9fee8954 100644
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
 				).WithSchema(parent).WithDisclaimers(allOfDisclaimers(underAllOf, nil)).WithSources(baseSource, nil))
 			})
 
-		checkAddedPropertiesDiff(
+		schemawalk.AddedProperties(
 			info.schemaDiff,
 			func(propertyPath string, propertyName string, propertyItem *openapi3.Schema, parent *diff.SchemaDiff, underAllOf bool) {
 				if slices.Contains(parent.Revision.Required, propertyName) {
@@ -61,10 +61,10 @@ func ResponseOptionalPropertyUpdatedCheck(diffReport *diff.Diff, operationsSourc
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
 				).WithSchema(parent).WithDisclaimers(allOfDisclaimers(underAllOf, nil)).WithSources(nil, revisionSource))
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
index cc46dfbd..176fb6cb 100644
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
 				).WithSchema(parent).WithDisclaimers(allOfDisclaimers(underAllOf, nil)).WithSources(baseSource, nil))
 			})
-		checkAddedPropertiesDiff(
+		schemawalk.AddedProperties(
 			info.schemaDiff,
 			func(propertyPath string, propertyName string, propertyItem *openapi3.Schema, parent *diff.SchemaDiff, underAllOf bool) {
 				id := ResponseRequiredPropertyAddedId
@@ -82,10 +82,10 @@ func ResponseRequiredPropertyUpdatedCheck(diffReport *diff.Diff, operationsSourc
 					return
 				}
 
-				revisionSource := propertySource(operationsSources, info.operationItem.Revision, propertyItem)
+				revisionSource := location.PropertySource(operationsSources, info.operationItem.Revision, propertyItem)
 				result = append(result, info.newChange(
 					id,
-					[]any{propertyFullName(propertyPath, propertyName), info.responseStatus},
+					[]any{schemawalk.PropertyFullName(propertyPath, propertyName), info.responseStatus},
 					"",
 				).WithSchema(parent).WithDisclaimers(allOfDisclaimers(underAllOf, nil)).WithSources(nil, revisionSource))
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
index 0dcad0d0..bc99f148 100644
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
@@ -166,7 +168,7 @@ func RequestParameterSchemaBecameFalseCheck(diffReport *diff.Diff, operationsSou
 		}
 
 		if id := falseSchemaChangeId(p.paramDiff.SchemaDiff, RequestParameterSchemaBecameFalseId, RequestParameterSchemaBecameNotFalseId); id != "" {
-			baseSource, revisionSource := SchemaFieldSources(operationsSources, p.opInfo.methodDiff, p.paramDiff.SchemaDiff, "type")
+			baseSource, revisionSource := location.SchemaFieldSources(operationsSources, p.opInfo.methodDiff, p.paramDiff.SchemaDiff, "type")
 			result = append(result, p.opInfo.NewApiChange(
 				id,
 				[]any{p.location, p.name},
@@ -174,14 +176,14 @@ func RequestParameterSchemaBecameFalseCheck(diffReport *diff.Diff, operationsSou
 			).WithSchema(p.paramDiff.SchemaDiff).WithSources(baseSource, revisionSource))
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
 					).WithSchema(propertyDiff).WithSources(baseSource, revisionSource))
 				}
@@ -199,7 +201,7 @@ func ResponseHeaderSchemaBecameFalseCheck(diffReport *diff.Diff, operationsSourc
 			return
 		}
 		if id := falseSchemaChangeId(h.headerDiff.SchemaDiff, ResponseHeaderSchemaBecameFalseId, ResponseHeaderSchemaBecameNotFalseId); id != "" {
-			baseSource, revisionSource := SchemaFieldSources(operationsSources, h.opInfo.methodDiff, h.headerDiff.SchemaDiff, "type")
+			baseSource, revisionSource := location.SchemaFieldSources(operationsSources, h.opInfo.methodDiff, h.headerDiff.SchemaDiff, "type")
 			result = append(result, h.opInfo.NewApiChange(
 				id,
 				[]any{h.name, h.responseStatus},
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
index 4157cfbc..dfdbf74a 100644
--- a/checker/checker.go
+++ b/checker/checker.go
@@ -40,12 +40,8 @@ func CheckBackwardCompatibilityUntilLevel(config *Config, diffReport *diff.Diff,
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
diff --git a/checker/list_of_types_core.go b/checker/list_of_types_core.go
index 7cab667c..dd285077 100644
--- a/checker/list_of_types_core.go
+++ b/checker/list_of_types_core.go
@@ -4,6 +4,8 @@ import (
 	"strings"
 
 	"github.com/getkin/kin-openapi/openapi3"
+	"github.com/oasdiff/oasdiff/checker/location"
+	"github.com/oasdiff/oasdiff/checker/schemawalk"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
@@ -29,23 +31,23 @@ func checkPropertyListOfTypesChange(opInfo opInfo, propertyPath string, property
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
@@ -91,7 +93,7 @@ func checkBodyListOfTypesChange(opInfo opInfo, schemaDiff *diff.SchemaDiff, medi
 		}
 	}
 
-	baseSource, revisionSource := SchemaFieldSources(opInfo.operationsSources, opInfo.methodDiff, schemaDiff, "type")
+	baseSource, revisionSource := location.SchemaFieldSources(opInfo.operationsSources, opInfo.methodDiff, schemaDiff, "type")
 	result = append(result, opInfo.NewApiChange(
 		messageId,
 		args,
@@ -124,7 +126,7 @@ func checkParameterListOfTypesChange(opInfo opInfo, paramDiff *diff.ParameterDif
 		args = []any{param.In, param.Name, joinTypes(listDiff.Added)}
 	}
 
-	baseSource, revisionSource := SchemaFieldSources(opInfo.operationsSources, opInfo.methodDiff, paramDiff.SchemaDiff, "type")
+	baseSource, revisionSource := location.SchemaFieldSources(opInfo.operationsSources, opInfo.methodDiff, paramDiff.SchemaDiff, "type")
 	result = append(result, opInfo.NewApiChange(
 		messageId,
 		args,
@@ -152,13 +154,13 @@ func checkParameterPropertyListOfTypesChange(opInfo opInfo, propertyPath string,
 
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
index dc7fdecb..8279953a 100644
--- a/checker/media_type_walker.go
+++ b/checker/media_type_walker.go
@@ -3,6 +3,7 @@ package checker
 import (
 	"github.com/getkin/kin-openapi/openapi3"
 
+	"github.com/oasdiff/oasdiff/checker/schemawalk"
 	"github.com/oasdiff/oasdiff/diff"
 )
 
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
@@ -98,9 +98,9 @@ type propertyInfo struct {
 	parent       *diff.SchemaDiff
 }
 
-// newChange shadows the promoted body-level helper so the claim decision is
-// made against the property's own schema diff (WithSchema recomputes claimed,
-// so the second call overrides the body-level decision).
+// newChange shadows the promoted body-level helper so the change records the
+// property's own schema diff rather than the body's: the second WithSchema
+// call replaces the first.
 func (p propertyInfo) newChange(id string, args []any, comment string) ApiChange {
 	return p.mediaTypeInfo.newChange(id, args, comment).WithSchema(p.propertyDiff).
 		WithDisclaimers(allOfDisclaimers(p.underAllOf, p.propertyDiff)).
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
diff --git a/checker/schemawalk/walk.go b/checker/schemawalk/walk.go
new file mode 100644
index 00000000..8ee07f0b
--- /dev/null
+++ b/checker/schemawalk/walk.go
@@ -0,0 +1,193 @@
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
+	// A shared $ref can reach the same diff through many property paths.
+	// Keep one representative path per parent and allOf context.
+	seen map[walkVisit]struct{}
+}
+
+type walkVisit struct {
+	schemaDiff *diff.SchemaDiff
+	parentDiff *diff.SchemaDiff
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
+	visit := walkVisit{schemaDiff: schemaDiff, parentDiff: parentDiff, underAllOf: underAllOf}
+	if _, ok := w.seen[visit]; ok {
+		return
+	}
+	w.seen[visit] = struct{}{}
+
+	if w.Enter != nil && (propertyName != "" || propertyPath != "") {
+		w.Enter(propertyPath, propertyName, schemaDiff, parentDiff, underAllOf)
+	}
+
+	if propertyName != "" {
+		propertyPath = PropertyFullName(propertyPath, propertyName)
+	}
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
diff --git a/checker/shared_subschema_walk_test.go b/checker/shared_subschema_walk_test.go
new file mode 100644
index 00000000..e4d92b88
--- /dev/null
+++ b/checker/shared_subschema_walk_test.go
@@ -0,0 +1,48 @@
+package checker_test
+
+import (
+	"testing"
+
+	"github.com/oasdiff/oasdiff/checker"
+	"github.com/oasdiff/oasdiff/diff"
+	"github.com/stretchr/testify/require"
+)
+
+// A change to one referenced component is one contract change for an operation,
+// regardless of how many properties provide paths to that component.
+func TestResponseSharedSchemaChangeReportedOncePerOperation(t *testing.T) {
+	base, err := open("../data/checker/shared_schema_base.yaml")
+	require.NoError(t, err)
+	revision, err := open("../data/checker/shared_schema_revision.yaml")
+	require.NoError(t, err)
+
+	d, sources, err := diff.GetWithOperationsSourcesMap(diff.NewConfig(), base, revision)
+	require.NoError(t, err)
+	changes := checker.CheckBackwardCompatibilityUntilLevel(
+		singleCheckConfig(checker.ResponseOptionalPropertyUpdatedCheck),
+		d, sources, checker.INFO,
+	)
+
+	require.Len(t, changes, 1)
+	require.Equal(t, checker.ResponseOptionalPropertyAddedId, changes[0].GetId())
+}
+
+func TestResponseSharedSchemaUsesStableRepresentativePath(t *testing.T) {
+	base, err := open("../data/checker/shared_schema_base.yaml")
+	require.NoError(t, err)
+	revision, err := open("../data/checker/shared_schema_revision.yaml")
+	require.NoError(t, err)
+
+	for range 30 {
+		d, sources, err := diff.GetWithOperationsSourcesMap(diff.NewConfig(), base, revision)
+		require.NoError(t, err)
+		changes := checker.CheckBackwardCompatibilityUntilLevel(
+			singleCheckConfig(checker.ResponseOptionalPropertyUpdatedCheck),
+			d, sources, checker.INFO,
+		)
+		require.Len(t, changes, 1)
+		change, ok := changes[0].(checker.ApiChange)
+		require.True(t, ok)
+		require.Equal(t, "left/extra", change.Args[0])
+	}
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
index 52aba6da..509d4f26 100644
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
@@ -179,9 +179,30 @@ var transitions = []transition{
 	},
 }
 
+// dropClaimed removes the changes a recognized transition explains, which the
+// transition reports instead. The rest no longer need the schema node they
+// kept for the decision, so it is cleared and the changes returned do not
+// hold on to the diff.
+func dropClaimed(changes Changes) Changes {
+	result := make(Changes, 0, len(changes))
+	for _, change := range changes {
+		apiChange, ok := change.(ApiChange)
+		if !ok {
+			result = append(result, change)
+			continue
+		}
+		if claimedByTransition(apiChange.schema, apiChange.Id) {
+			continue
+		}
+		apiChange.schema = nil
+		result = append(result, apiChange)
+	}
+	return result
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
index b5431734..82b00677 100644
--- a/checker/transition_claims_internal_test.go
+++ b/checker/transition_claims_internal_test.go
@@ -66,7 +66,26 @@ func TestClaimedByTransition(t *testing.T) {
 	require.False(t, claimedByTransition(nullable, "no-such-rule"), "unregistered id")
 	require.False(t, claimedByTransition(&diff.SchemaDiff{}, RequestPropertyTypeChangedId), "no transition present")
 
-	// WithSchema is the construction-time entry point for the decision.
-	require.True(t, ApiChange{Id: RequestPropertyEnumValueRemovedId}.WithSchema(nullable).claimed)
-	require.False(t, ApiChange{Id: RequestPropertyEnumValueRemovedId}.WithSchema(nil).claimed)
+	// A change keeps the last node recorded for it, and is claimed from that
+	// node: a property's own diff replaces the body's it was first given.
+	change := ApiChange{Id: RequestPropertyEnumValueRemovedId}.WithSchema(&diff.SchemaDiff{}).WithSchema(nullable)
+	require.True(t, claimedByTransition(change.schema, change.Id))
+	change = ApiChange{Id: RequestPropertyEnumValueRemovedId}.WithSchema(nullable).WithSchema(nil)
+	require.False(t, claimedByTransition(change.schema, change.Id))
+}
+
+// The claimed change goes, the other loses the node it kept for the decision,
+// and a change that is not an ApiChange passes through.
+func TestDropClaimed(t *testing.T) {
+	nullable := &diff.SchemaDiff{NullableWrappingDiff: &diff.NullableWrappingDiff{NullabilityAdded: true}}
+	claimed := ApiChange{Id: RequestPropertyEnumValueRemovedId}.WithSchema(nullable)
+	kept := ApiChange{Id: RequestParameterBecameNullableId}.WithSchema(nullable)
+	component := ComponentChange{Id: APIComponentsSecurityComponentOauthUrlUpdatedId}
+
+	result := dropClaimed(Changes{claimed, kept, component})
+
+	require.Len(t, result, 2)
+	require.Equal(t, RequestParameterBecameNullableId, result[0].GetId())
+	require.Nil(t, result[0].(ApiChange).schema)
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
index 7d61fb29..31e27b8b 100644
--- a/diff/diff.go
+++ b/diff/diff.go
@@ -268,6 +268,8 @@ func getDiff(config *Config, state *state, s1, s2 *openapi3.T) (*Diff, error) {
 
 func getDiffInternal(config *Config, state *state, s1, s2 *openapi3.T) (*Diff, error) {
 
+	state.baseComponents, state.revisionComponents = componentNames(s1), componentNames(s2)
+
 	result := newDiff()
 	var err error
 
diff --git a/diff/schema_component_test.go b/diff/schema_component_test.go
new file mode 100644
index 00000000..aa632b49
--- /dev/null
+++ b/diff/schema_component_test.go
@@ -0,0 +1,74 @@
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
+// the $ref. A $ref to a schema inside a component is not named after it.
+func TestSchemaDiff_ComponentNameOfRefWithOverride(t *testing.T) {
+	schemaDiff := componentNameDiff(t, "../data/component-ref-override1.yaml", "../data/component-ref-override2.yaml")
+
+	left := schemaDiff.PropertiesDiff.Modified["left"]
+	require.Equal(t, "Shared", left.BaseComponent)
+	require.Equal(t, "Shared", left.RevisionComponent)
+
+	nested := schemaDiff.PropertiesDiff.Modified["nested"]
+	require.Empty(t, nested.BaseComponent)
+	require.Empty(t, nested.RevisionComponent)
+}
diff --git a/diff/schema_diff.go b/diff/schema_diff.go
index 7042f5dd..7268bfef 100644
--- a/diff/schema_diff.go
+++ b/diff/schema_diff.go
@@ -92,11 +92,23 @@ type SchemaDiff struct {
 	// Base and Revision point to the compared schema objects for reference in checkers
 	Base     *openapi3.Schema `json:"-" yaml:"-"`
 	Revision *openapi3.Schema `json:"-" yaml:"-"`
+
+	// The components.schemas entry each compared schema is, empty for a
+	// schema written inline: a schema object does not carry its own name.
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
index af98d742..f714671f 100644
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
diff --git a/diff/state.go b/diff/state.go
index faf8f2ab..ee0944e1 100644
--- a/diff/state.go
+++ b/diff/state.go
@@ -1,9 +1,48 @@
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
+// named from the $ref. A $ref into an entry, rather than to one, names a
+// schema inside it and has no name.
+func componentName(names map[*openapi3.Schema]string, schema *openapi3.SchemaRef) string {
+	if name, ok := names[schema.Value]; ok {
+		return name
+	}
+	name, ok := strings.CutPrefix(schema.Ref, "#/components/schemas/")
+	if !ok || strings.Contains(name, "/") {
+		return ""
+	}
+	return name
+}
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
diff --git a/formatters/changes_test.go b/formatters/changes_test.go
index 7669817d..d0691d47 100644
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
CONTROL_PATCH
