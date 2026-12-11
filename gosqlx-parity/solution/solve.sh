#!/bin/bash
# Reference solution: the upstream change set 31b5b1c..50fb716 (ajitpratap0/GoSQLX #525 #526 #527 #529
# #532 #534 #535 plus the CI/website/security PRs merged with them), i.e. the source the reference
# binaries are built from, minus go.mod/go.sum: those only bump dependency versions (security
# alerts), which an offline container cannot fetch and which do not touch the judged surface.
set -euo pipefail
cd "${REPO:-/workspace/repo}"
git apply --whitespace=nowarn <<'UPSTREAM_PATCH'
diff --git a/.github/workflows/claude-code-review.yml b/.github/workflows/claude-code-review.yml
index a899609..ae00449 100644
--- a/.github/workflows/claude-code-review.yml
+++ b/.github/workflows/claude-code-review.yml
@@ -7,12 +7,11 @@ on:
 
 jobs:
   claude-review:
-    # Optional: Filter by PR author
-    # if: |
-    #   github.event.pull_request.user.login == 'external-contributor' ||
-    #   github.event.pull_request.user.login == 'new-developer' ||
-    #   github.event.pull_request.author_association == 'FIRST_TIME_CONTRIBUTOR'
-    
+    # Fork PRs get a read-only GITHUB_TOKEN and no secrets, so the action fails
+    # with 403 when posting its comment. Skip them; maintainers can still
+    # request a review with an @claude comment.
+    if: github.event_name == 'workflow_dispatch' || github.event.pull_request.head.repo.full_name == github.repository
+
     runs-on: ubuntu-latest
     permissions:
       contents: read
@@ -28,46 +27,30 @@ jobs:
 
       - name: Run Claude Code Review
         id: claude-review
-        uses: anthropics/claude-code-action@beta
+        uses: anthropics/claude-code-action@v1
         with:
           claude_code_oauth_token: ${{ secrets.CLAUDE_CODE_OAUTH_TOKEN }}
           github_token: ${{ secrets.GITHUB_TOKEN }}
 
-          # Optional: Specify model (defaults to Claude Sonnet 4, uncomment for Claude Opus 4.1)
-          # model: "claude-opus-4-1-20250805"
+          # Keep the v0-style sticky progress comment that the review is posted into
+          # (v1 rejects track_progress on workflow_dispatch, so only enable it for PR events)
+          track_progress: ${{ github.event_name == 'pull_request' }}
+          use_sticky_comment: true
+
+          prompt: |
+            REPO: ${{ github.repository }}
+            PR NUMBER: ${{ github.event.pull_request.number }}
 
-          # Direct prompt for automated review (no @claude mention needed)
-          direct_prompt: |
             Please review this pull request and provide feedback on:
             - Code quality and best practices
             - Potential bugs or issues
             - Performance considerations
             - Security concerns
             - Test coverage
-            
-            Be constructive and helpful in your feedback.
 
-          use_sticky_comment: true
-          
-          # Optional: Customize review based on file types
-          # direct_prompt: |
-          #   Review this PR focusing on:
-          #   - For TypeScript files: Type safety and proper interface usage
-          #   - For API endpoints: Security, input validation, and error handling
-          #   - For React components: Performance, accessibility, and best practices
-          #   - For tests: Coverage, edge cases, and test quality
-          
-          # Optional: Different prompts for different authors
-          # direct_prompt: |
-          #   ${{ github.event.pull_request.author_association == 'FIRST_TIME_CONTRIBUTOR' && 
-          #   'Welcome! Please review this PR from a first-time contributor. Be encouraging and provide detailed explanations for any suggestions.' ||
-          #   'Please provide a thorough code review focusing on our coding standards and best practices.' }}
-          
-          # Optional: Add specific tools for running tests or linting
-          # allowed_tools: "Bash(npm run test),Bash(npm run lint),Bash(npm run typecheck)"
-          
-          # Optional: Skip review for certain conditions
-          # if: |
-          #   !contains(github.event.pull_request.title, '[skip-review]') &&
-          #   !contains(github.event.pull_request.title, '[WIP]')
+            Be constructive and helpful in your feedback.
 
+          # Pin the model: the action's built-in default can be retired (claude-sonnet-4-20250514 returned 404)
+          claude_args: |
+            --model claude-sonnet-5-5
+            --allowedTools "mcp__github_inline_comment__create_inline_comment,Bash(gh pr comment:*),Bash(gh pr diff:*),Bash(gh pr view:*)"
diff --git a/.github/workflows/claude.yml b/.github/workflows/claude.yml
index bc77307..a3b502b 100644
--- a/.github/workflows/claude.yml
+++ b/.github/workflows/claude.yml
@@ -32,33 +32,14 @@ jobs:
 
       - name: Run Claude Code
         id: claude
-        uses: anthropics/claude-code-action@beta
+        uses: anthropics/claude-code-action@v1
         with:
           claude_code_oauth_token: ${{ secrets.CLAUDE_CODE_OAUTH_TOKEN }}
 
           # This is an optional setting that allows Claude to read CI results on PRs
           additional_permissions: |
             actions: read
-          
-          # Optional: Specify model (defaults to Claude Sonnet 4, uncomment for Claude Opus 4.1)
-          # model: "claude-opus-4-1-20250805"
-          
-          # Optional: Customize the trigger phrase (default: @claude)
-          # trigger_phrase: "/claude"
-          
-          # Optional: Trigger when specific user is assigned to an issue
-          # assignee_trigger: "claude-bot"
-          
-          # Optional: Allow Claude to run specific commands
-          # allowed_tools: "Bash(npm install),Bash(npm run build),Bash(npm run test:*),Bash(npm run lint:*)"
-          
-          # Optional: Add custom instructions for Claude to customize its behavior for your project
-          # custom_instructions: |
-          #   Follow our coding standards
-          #   Ensure all new code has tests
-          #   Use TypeScript for new files
-          
-          # Optional: Custom environment variables for Claude
-          # claude_env: |
-          #   NODE_ENV: test
 
+          # Pin the model: the action's built-in default can be retired (claude-sonnet-4-20250514 returned 404)
+          claude_args: |
+            --model claude-sonnet-5-5
diff --git a/.github/workflows/glama-sync.yml b/.github/workflows/glama-sync.yml
index 6ed37e9..49e6427 100644
--- a/.github/workflows/glama-sync.yml
+++ b/.github/workflows/glama-sync.yml
@@ -82,59 +82,59 @@ jobs:
           fi
 
           python3 - <<'PYEOF'
-import os, sys, urllib.request, urllib.parse, json
-
-cookie = os.environ["GLAMA_SESSION_COOKIE"]
-sha    = os.environ["COMMIT_SHA"]
-tag    = os.environ["RELEASE_TAG"]
-
-# Build steps run inside Glama's debian:bookworm-slim container.
-# Update the Go version below when go.mod bumps the minimum Go requirement.
-build_steps = json.dumps([
-    "curl -fsSL -o /tmp/go.tar.gz https://go.dev/dl/go1.26.1.linux-amd64.tar.gz",
-    "tar -C /usr/local -xzf /tmp/go.tar.gz",
-    "PATH=/usr/local/go/bin:$PATH /usr/local/go/bin/go build -ldflags='-s -w' -o /app/gosqlx-mcp ./cmd/gosqlx-mcp",
-])
-cmd_args    = json.dumps(["mcp-proxy", "--", "/app/gosqlx-mcp", "--stdio"])
-arg_schema  = json.dumps({"properties": {}, "required": [], "type": "object"})
-placeholder = json.dumps({"GOSQLX_MCP_HOST": "0.0.0.0"})
-
-payload = urllib.parse.urlencode({
-    "intent":               "build",
-    "nodeVersion":          "25",
-    "pythonVersion":        "3.14",
-    "pinnedCommitSha":      sha,
-    "buildSteps":           build_steps,
-    "cmdArguments":         cmd_args,
-    "argumentsJsonSchema":  arg_schema,
-    "placeholderArguments": placeholder,
-}).encode()
-
-req = urllib.request.Request(
-    "https://glama.ai/mcp/servers/ajitpratap0/GoSQLX/admin/dockerfile?index",
-    data=payload,
-    headers={
-        "Cookie":       cookie,
-        "Content-Type": "application/x-www-form-urlencoded",
-    },
-)
-
-# Disable auto-redirect to inspect the Location header.
-class NoRedirect(urllib.request.HTTPErrorProcessor):
-    def http_response(self, request, response): return response
-    https_response = http_response
-
-opener   = urllib.request.build_opener(NoRedirect)
-resp     = opener.open(req)
-status   = resp.status
-location = resp.headers.get("Location", "")
-
-print(f"HTTP {status}  Location: {location}")
-
-if any(x in location for x in ("sign-up", "sign_up", "login", "auth")):
-    print("::error::Glama auth failed — GLAMA_SESSION_COOKIE is expired or invalid.")
-    print("Refresh: DevTools → Network → copy Cookie header → update GLAMA_SESSION_COOKIE secret.")
-    sys.exit(1)
-
-print(f"Glama build triggered for {tag} (pinned to {sha[:8]})")
-PYEOF
+          import os, sys, urllib.request, urllib.parse, json
+
+          cookie = os.environ["GLAMA_SESSION_COOKIE"]
+          sha    = os.environ["COMMIT_SHA"]
+          tag    = os.environ["RELEASE_TAG"]
+
+          # Build steps run inside Glama's debian:bookworm-slim container.
+          # Update the Go version below when go.mod bumps the minimum Go requirement.
+          build_steps = json.dumps([
+              "curl -fsSL -o /tmp/go.tar.gz https://go.dev/dl/go1.26.1.linux-amd64.tar.gz",
+              "tar -C /usr/local -xzf /tmp/go.tar.gz",
+              "PATH=/usr/local/go/bin:$PATH /usr/local/go/bin/go build -ldflags='-s -w' -o /app/gosqlx-mcp ./cmd/gosqlx-mcp",
+          ])
+          cmd_args    = json.dumps(["mcp-proxy", "--", "/app/gosqlx-mcp", "--stdio"])
+          arg_schema  = json.dumps({"properties": {}, "required": [], "type": "object"})
+          placeholder = json.dumps({"GOSQLX_MCP_HOST": "0.0.0.0"})
+
+          payload = urllib.parse.urlencode({
+              "intent":               "build",
+              "nodeVersion":          "25",
+              "pythonVersion":        "3.14",
+              "pinnedCommitSha":      sha,
+              "buildSteps":           build_steps,
+              "cmdArguments":         cmd_args,
+              "argumentsJsonSchema":  arg_schema,
+              "placeholderArguments": placeholder,
+          }).encode()
+
+          req = urllib.request.Request(
+              "https://glama.ai/mcp/servers/ajitpratap0/GoSQLX/admin/dockerfile?index",
+              data=payload,
+              headers={
+                  "Cookie":       cookie,
+                  "Content-Type": "application/x-www-form-urlencoded",
+              },
+          )
+
+          # Disable auto-redirect to inspect the Location header.
+          class NoRedirect(urllib.request.HTTPErrorProcessor):
+              def http_response(self, request, response): return response
+              https_response = http_response
+
+          opener   = urllib.request.build_opener(NoRedirect)
+          resp     = opener.open(req)
+          status   = resp.status
+          location = resp.headers.get("Location", "")
+
+          print(f"HTTP {status}  Location: {location}")
+
+          if any(x in location for x in ("sign-up", "sign_up", "login", "auth")):
+              print("::error::Glama auth failed — GLAMA_SESSION_COOKIE is expired or invalid.")
+              print("Refresh: DevTools → Network → copy Cookie header → update GLAMA_SESSION_COOKIE secret.")
+              sys.exit(1)
+
+          print(f"Glama build triggered for {tag} (pinned to {sha[:8]})")
+          PYEOF
diff --git a/.github/workflows/integrations.yml b/.github/workflows/integrations.yml
index 17393c2..40d870e 100644
--- a/.github/workflows/integrations.yml
+++ b/.github/workflows/integrations.yml
@@ -22,6 +22,7 @@ jobs:
       - uses: actions/setup-go@v5
         with:
           go-version: '1.26'
+          check-latest: true
       - run: go mod tidy
       - run: go test -race -timeout 60s ./...
 
@@ -36,5 +37,6 @@ jobs:
       - uses: actions/setup-go@v5
         with:
           go-version: '1.26'
+          check-latest: true
       - run: go mod tidy
       - run: go test -race -timeout 60s ./...
diff --git a/.github/workflows/lighthouse.yml b/.github/workflows/lighthouse.yml
index d3f0066..33c64ae 100644
--- a/.github/workflows/lighthouse.yml
+++ b/.github/workflows/lighthouse.yml
@@ -21,6 +21,7 @@ jobs:
         uses: actions/setup-go@v5
         with:
           go-version: '1.26'
+          check-latest: true
 
       - name: Build WASM
         run: |
diff --git a/.github/workflows/lint.yml b/.github/workflows/lint.yml
index 4ced0ee..598e08d 100644
--- a/.github/workflows/lint.yml
+++ b/.github/workflows/lint.yml
@@ -18,6 +18,7 @@ jobs:
       uses: actions/setup-go@v5
       with:
         go-version: '1.26'
+        check-latest: true
 
     - name: golangci-lint
       uses: golangci/golangci-lint-action@v7
diff --git a/.github/workflows/release.yml b/.github/workflows/release.yml
index b67c4d2..ecaebde 100644
--- a/.github/workflows/release.yml
+++ b/.github/workflows/release.yml
@@ -22,6 +22,7 @@ jobs:
       uses: actions/setup-go@v5
       with:
         go-version: '1.26'
+        check-latest: true
 
     - name: Install Task
       run: go install github.com/go-task/task/v3/cmd/task@latest
diff --git a/.github/workflows/scorecard.yml b/.github/workflows/scorecard.yml
index 8e0fe87..13653ee 100644
--- a/.github/workflows/scorecard.yml
+++ b/.github/workflows/scorecard.yml
@@ -26,7 +26,7 @@ jobs:
           persist-credentials: false
 
       - name: Run analysis
-        uses: ossf/scorecard-action@v2.4.0
+        uses: ossf/scorecard-action@v2.4.4
         with:
           results_file: results.sarif
           results_format: sarif
diff --git a/.github/workflows/security.yml b/.github/workflows/security.yml
index d52b884..996d284 100644
--- a/.github/workflows/security.yml
+++ b/.github/workflows/security.yml
@@ -31,6 +31,7 @@ jobs:
         uses: actions/setup-go@v5
         with:
           go-version: '1.26'  # Match project requirements in go.mod
+          check-latest: true
           cache: true
 
       - name: Run GoSec Security Scanner
@@ -194,6 +195,7 @@ jobs:
         uses: actions/setup-go@v5
         with:
           go-version: '1.26'  # Match project requirements in go.mod
+          check-latest: true
           cache: true
 
       - name: Install govulncheck
diff --git a/.github/workflows/test.yml b/.github/workflows/test.yml
index ba7e45e..0e1048d 100644
--- a/.github/workflows/test.yml
+++ b/.github/workflows/test.yml
@@ -20,6 +20,7 @@ jobs:
       uses: actions/setup-go@v5
       with:
         go-version: ${{ matrix.go-version }}
+        check-latest: true
 
     - name: Build
       run: go build -v ./...
@@ -46,6 +47,7 @@ jobs:
       uses: actions/setup-go@v5
       with:
         go-version: ${{ matrix.go }}
+        check-latest: true
         cache: true
 
     - name: Get dependencies
@@ -72,6 +74,7 @@ jobs:
       uses: actions/setup-go@v5
       with:
         go-version: '1.26'
+        check-latest: true
         cache: true
 
     - name: Install Task
@@ -92,6 +95,7 @@ jobs:
       uses: actions/setup-go@v5
       with:
         go-version: '1.26'
+        check-latest: true
         cache: true
 
     - name: Install Task
@@ -113,6 +117,7 @@ jobs:
       uses: actions/setup-go@v5
       with:
         go-version: '1.26'
+        check-latest: true
         cache: true
 
     - name: Run benchmarks
@@ -132,6 +137,7 @@ jobs:
       uses: actions/setup-go@v5
       with:
         go-version: '1.26'
+        check-latest: true
         cache: true
 
     - name: Run performance regression tests
@@ -149,6 +155,7 @@ jobs:
       uses: actions/setup-go@v5
       with:
         go-version: '1.26'
+        check-latest: true
         cache: true
 
     - name: Run fuzz regression (corpus only)
diff --git a/.github/workflows/vscode-publish.yml b/.github/workflows/vscode-publish.yml
index 7723d23..f678fa4 100644
--- a/.github/workflows/vscode-publish.yml
+++ b/.github/workflows/vscode-publish.yml
@@ -51,6 +51,7 @@ jobs:
         uses: actions/setup-go@v5
         with:
           go-version: '1.26'
+          check-latest: true
 
       - name: Cross-compile binary
         env:
diff --git a/.github/workflows/website.yml b/.github/workflows/website.yml
index de7adfd..073d0f0 100644
--- a/.github/workflows/website.yml
+++ b/.github/workflows/website.yml
@@ -31,6 +31,7 @@ jobs:
         uses: actions/setup-go@v5
         with:
           go-version: '1.26'
+          check-latest: true
 
       - name: Build WASM
         run: |
diff --git a/CHANGELOG.md b/CHANGELOG.md
index 5810b78..e69de29 100644
--- a/CHANGELOG.md
+++ b/CHANGELOG.md
@@ -1,1816 +0,0 @@
-# Changelog
-
-All notable changes to GoSQLX will be documented in this file.
-
-The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/),
-and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).
-
-## [Unreleased]
-
-## [1.14.0] - 2026-04-12 — Dialect-Aware Transforms, Snowflake 100%, Schema Introspection
-
-Headline themes: dialect-aware transforms, Snowflake at 100% of the QA corpus, ClickHouse significantly expanded (83% of the QA corpus, up from 53%), live schema introspection, SQL transpilation, and first-class integration sub-modules (OpenTelemetry and GORM). Drop-in upgrade from v1.13.0 — no breaking changes.
-
-### Added
-
-#### Dialect-aware formatting (closes #479)
-- **`transform.FormatSQLWithDialect(stmt, keywords.SQLDialect)`**: renders an AST using dialect-specific row-limiting syntax — `SELECT TOP n` for SQL Server, `FETCH FIRST n ROWS ONLY` for Oracle, `LIMIT n` for PostgreSQL/MySQL/SQLite/Snowflake/ClickHouse/MariaDB
-- **`transform.ParseSQLWithDialect(sql, keywords.SQLDialect)`**: dialect-aware parsing convenience wrapper
-- `FormatOptions.Dialect` field threads dialect through the formatter pipeline
-- `normalizeSelectForDialect()` converts `Limit`/`Offset` into `TopClause` (SQL Server) or `FetchClause` (Oracle) on a shallow copy — original AST never mutated
-- Parsed `TopClause` now renders (previously silently dropped — a long-standing bug)
-- SQL Server pagination: `OFFSET m ROWS FETCH NEXT n ROWS ONLY` when both limit and offset are set
-- PR #507
-
-#### Snowflake dialect (100% QA corpus — 87/87 queries, epic #483)
-- **`MATCH_RECOGNIZE`** clause (SQL:2016 R010): PARTITION BY, ORDER BY, MEASURES, ONE/ALL ROWS PER MATCH, AFTER MATCH SKIP, PATTERN, DEFINE (PR #506)
-- **`@stage` references** in FROM clause with optional path and file format (PR #505)
-- **`MINUS` as EXCEPT synonym** for Snowflake/Oracle (PR #494); fix for MINUS-as-alias edge case (PR #504)
-- **`SAMPLE` / `TABLESAMPLE`** clause with BERNOULLI/ROW/SYSTEM/BLOCK methods (PR #501)
-- **`QUALIFY`** clause for window-function filtering (Snowflake/BigQuery) (PR #490)
-- **VARIANT colon-path expressions** (`expr:field.sub[0]`) (PR #496)
-- **Time-travel** `AT`/`BEFORE`/`CHANGES` on table references (PR #495)
-- **`LATERAL FLATTEN`** table function + named arguments (`name => expr`) (PR #492)
-- **`TRY_CAST`** + `IGNORE NULLS` / `RESPECT NULLS` for window functions (PR #486)
-- **`LIKE ANY`/`LIKE ALL`** and `ILIKE ANY`/`ILIKE ALL` quantifiers (PR #500)
-- **`USE [WAREHOUSE|DATABASE|SCHEMA|ROLE]`** and `DESCRIBE` with object-kind prefixes (PR #491)
-- **`COPY INTO`**, `PUT`, `GET`, `LIST`, `REMOVE` parse-only stubs (PR #499)
-- **`CREATE STAGE`/`STREAM`/`TASK`/`PIPE`/`FILE FORMAT`/`WAREHOUSE`/`DATABASE`/`SCHEMA`/`ROLE`/`SEQUENCE`/`FUNCTION`/`PROCEDURE`** parse-only stubs (PR #498)
-- **`CLUSTER BY`**, `COPY GRANTS`, and CTAS (`CREATE TABLE ... AS SELECT`) for CREATE TABLE (PR #504)
-- **`ILIKE`** + PIVOT/UNPIVOT support for Snowflake dialect (PR #484)
-
-#### ClickHouse dialect (69/83 QA corpus — 83%, up from 53% in v1.13.0, epic #482)
-- Remaining ClickHouse QA gaps (tracked for v1.15): ARRAY JOIN / LEFT ARRAY JOIN, LIMIT n,m BY, named window definitions, scalar CTE subqueries, CREATE MATERIALIZED VIEW / DISTRIBUTED TABLE, SAMPLE with decimal and OFFSET, standalone SELECT ... SETTINGS without preceding FROM/WHERE
-- **Reserved-word identifiers**: `table`, `partition`, `tables`, `databases` now valid as column/identifier names (closes #480, PR #481)
-- **Nested column types**: `Nullable(T)`, `Array(T)`, `Map(K,V)`, `LowCardinality(T)` in CREATE TABLE (PR #488)
-- **Engine clauses**: `MergeTree()`, `ORDER BY`, `PARTITION BY`, `PRIMARY KEY`, `SAMPLE BY`, `TTL`, `SETTINGS` (PR #488)
-- **Parametric aggregates**: `quantile(0.95)(duration)` double-paren syntax (PR #487)
-- **Bare-bracket array literals**: `[1, 2, 3]` without ARRAY keyword (PR #485)
-- **`ORDER BY ... WITH FILL`** with FROM/TO/STEP (PR #493)
-- **`CODEC(...)`** column compression option (PR #497)
-- **`WITH TOTALS`** in GROUP BY, **`LIMIT ... BY`** clause, **ANY/ALL JOIN** strictness prefix, `DEFAULT` as identifier (PR #503)
-- **`SETTINGS`** clause on SELECT and in CREATE TABLE, **`TTL`** column clause, **`INSERT ... FORMAT`** (JSONEachRow, CSV, Parquet, etc.) (PR #489)
-
-#### MariaDB dialect
-- New `DialectMariaDB` extending MySQL (`mariadb`) (PR #431)
-- **SEQUENCE DDL**: `CREATE/DROP/ALTER SEQUENCE` with full option set (START WITH, INCREMENT BY, MINVALUE/MAXVALUE, CYCLE, CACHE, NOCACHE)
-- **Temporal tables**: `FOR SYSTEM_TIME`, `WITH SYSTEM VERSIONING`, `PERIOD FOR`
-- **Hierarchical queries**: `CONNECT BY` with `PRIOR`, `START WITH`, `NOCYCLE`
-- Added to playground and WASM dialect map (PR #432)
-
-#### SQL Server enhancements
-- **PIVOT / UNPIVOT** clause parsing (T-SQL) (PR #477)
-
-#### SQL Transpilation (`pkg/transpiler`)
-- **`Transpile(sql, from, to keywords.SQLDialect)`**: composable rewrite-rule pipeline for cross-dialect conversion (PR #449)
-  - MySQL → PostgreSQL: `AUTO_INCREMENT` → `SERIAL`/`BIGSERIAL`, `TINYINT(1)` → `BOOLEAN`
-  - PostgreSQL → MySQL: `SERIAL` → `INT AUTO_INCREMENT`, `ILIKE` → `LOWER() LIKE LOWER()`
-  - PostgreSQL → SQLite: `SERIAL`/`BIGSERIAL` → `INTEGER`, array types → `TEXT`
-- **`gosqlx.Transpile()`** top-level convenience wrapper
-- **`gosqlx transpile --from <dialect> --to <dialect>`** CLI subcommand
-
-#### Live schema introspection (`pkg/schema/db`)
-- **`Loader` interface** with `DatabaseSchema`/`Table`/`Column`/`Index`/`ForeignKey` types (PR #448)
-- **PostgreSQL loader** (`pkg/schema/postgres`): introspects tables, columns (with primary/unique flags), indexes, and foreign keys via `information_schema` and `pg_catalog`
-- **MySQL loader** (`pkg/schema/mysql`): introspects tables, columns, indexes, and foreign keys via `information_schema`
-- **SQLite loader** (`pkg/schema/sqlite`): introspects via PRAGMA commands (pure Go, no cgo)
-- **`gosqlx.LoadSchema()`** top-level dialect-agnostic convenience wrapper
-- Integration tests using `testcontainers-go` v0.32.0 for PostgreSQL and MySQL loaders
-
-#### DML Transform API (`pkg/transform`)
-- `AddSetClause`, `SetClause`, `RemoveSetClause`, `ReplaceSetClause` for UPDATE statements (PR #446)
-- `AddReturning`, `RemoveReturning` for INSERT/UPDATE/DELETE (PR #446)
-
-#### Linter — expanded from 10 to 30 rules (PR #445)
-- New rule categories: **safety**, **performance**, **naming** (alongside existing style and whitespace)
-- Rules cover SQL injection patterns, missing WHERE clauses on UPDATE/DELETE, implicit type conversions, inconsistent identifier casing, table aliasing conventions, and more
-- See `docs/LINTING_RULES.md` for full reference
-
-#### Optimization Advisor (`pkg/advisor`)
-- 12 new optimization rules: **OPT-009 through OPT-020** (PR #464)
-- `gosqlx optimize` CLI subcommand runs the full advisor pipeline
-
-#### Fingerprinting (`pkg/fingerprint`)
-- **`Normalize(sql)`** canonicalizes literals (`WHERE id = 123` → `WHERE id = ?`) (PR #463)
-- **`Fingerprint(sql)`** returns SHA-256 hash of normalized query for deduplication and query caches
-- Integration with advisor and linter for aggregated findings
-
-#### Integrations (sub-modules)
-- **`integrations/opentelemetry/`**: `InstrumentedParse()` wraps `gosqlx.Parse()` with OpenTelemetry spans including `db.system`, `db.statement.type`, `db.sql.tables`, `db.sql.columns` attributes (PR #451)
-- **`integrations/gorm/`**: GORM plugin that records executed query metadata (tables, columns, statement type) via GoSQLX parsing with GORM SQL normalization (backtick identifiers, `?` placeholders); exposes `Stats()` and `Reset()` APIs (PR #452)
-- CI workflow for integration sub-modules (`.github/workflows/integrations.yml`)
-
-#### Parser / AST additions
-- **DDL formatter**, **`CONNECT BY`** hierarchical queries, **`SAMPLE`** clause (PR #472)
-- **JSON function parsing** improvements (PR #460)
-- **`gosqlx stats`** CLI subcommand exposes object pool utilization (PR #459)
-- **`gosqlx watch`** CLI subcommand for continuous validation (PR #458)
-- **`gosqlx action`** GitHub Actions integration with inline annotations (PR #443)
-
-#### C binding
-- Coverage hardened from **18% to 93%** via comprehensive test suite (PR #447)
-
-#### Docs, website, and CI
-- "Who's Using GoSQLX" section in README (PR #475)
-- OpenSSF Scorecard security analysis workflow (PR #443)
-- Sentry → GitHub Issues automation (PR #438)
-- Website: mobile responsiveness improvements (PR #441), comprehensive a11y/UX audit (PR #440)
-- MariaDB + Snowflake added to playground dialect dropdown (PR #432)
-
-### Changed
-- **OpenTelemetry SDK** bumped from v1.42.0 to v1.43.0 to address **CVE-2026-39883** (PR #502)
-- Linter rule count exposed in glama.json, docs, and CLI help (10 → 30)
-- Docs: SQL compatibility matrix updated to reflect Snowflake and ClickHouse 100% pass rate
-
-### Fixed
-- **SQL Server TOP rendering**: parsed `TopClause` values now correctly render in formatted output (PR #507). Round-trippers that parse `SELECT TOP 10 * FROM users` and format again will see `TOP 10` preserved — previously it was silently dropped.
-- **Snowflake ILIKE + PIVOT/UNPIVOT** parse-time fix (PR #484)
-- **MINUS consumed as select-list alias**: `SELECT 1 MINUS SELECT 2` now correctly treats MINUS as a set operator (PR #494)
-- **ClickHouse production playground WASM 404**: committed `gosqlx.wasm` to git, removed auto-commit step blocked by branch protection (PRs #423, #424)
-- **Playground React error #310**: `useState`/`useCallback` now above early returns (PR #429)
-- Website: Vercel Analytics, Speed Insights, and CSP fixes (PR #433); Sentry hydration mismatch (PRs #434, #437, #439)
-- CI: `testcontainers` skip on Windows; `.trivyignore` entries for unfixable transitive CVEs; graceful handling of `glama-sync` on non-GA runners
-
-### Deprecated
-Carried over from v1.13.0 (no new deprecations in v1.14.0):
-- `parser.Parse([]token.Token)` — use `ParseFromModelTokens` instead
-- `ParseFromModelTokensWithPositions` — consolidated into `ParseFromModelTokens`
-- `ConversionResult.PositionMapping` — always nil, will be removed in v2
-
-### Security
-- **CVE-2026-39883** (HIGH, `go.opentelemetry.io/otel/sdk`): resolved by upgrading to v1.43.0 (PR #502)
-- **`.trivyignore`** entries audited and documented — all remaining ignores are transitive test-only (Docker via testcontainers) or npm-only (website build-time dependencies, not shipped in Go binaries)
-
-### Companion releases
-- **VS Code extension**: bumped to **1.14.0** — tracks library version, no behavioral changes
-- **MCP server**: bumped to **1.14.0** — glama.json updated with MariaDB and ClickHouse in dialect list
-- **`pygosqlx` Python bindings**: bumped to **0.2.0** — Python bindings follow an independent semver track (alpha) since they have not yet received the same QA sweep as the core library
-
-## [1.13.0] - 2026-03-20 — ClickHouse Dialect & LSP Semantic Tokens
-
-### Added
-- ClickHouse SQL dialect support (`DialectClickHouse = "clickhouse"`) with 30+ keywords
-- `PrewhereClause` field on `SelectStatement` AST for ClickHouse PREWHERE optimization
-- `Final` field on `TableReference` for ClickHouse MergeTree FINAL modifier
-- PREWHERE clause parsing in ClickHouse dialect mode
-- FINAL modifier parsing in ClickHouse dialect mode
-- GLOBAL IN / GLOBAL NOT IN expression parsing (ClickHouse)
-- ClickHouse data types: FixedString, LowCardinality, Nullable, DateTime64, IPv4, IPv6
-- MergeTree engine family keywords (MERGETREE, REPLACINGMERGETREE, AGGREGATINGMERGETREE, etc.)
-- LSP semantic token provider (`textDocument/semanticTokens/full`) with 6-type legend: keyword, identifier, number, string, operator, comment
-- LSP diagnostic debouncing (300ms) — prevents excessive re-parsing on rapid typing
-- LSP document cleanup on `textDocument/didClose`
-- Glama MCP registry integration with stdio transport support
-- Auto-trigger Glama build on GitHub release via CI (`glama-sync.yml`)
-- Sentry error monitoring, tracing, and session replay on website
-
-### Changed
-- `ParseFromModelTokens` is now the canonical parse entry point (positions always populated)
-- Docker base image Go 1.25 → 1.26 to match go.mod requirement
-- Next.js 16.1.6 → 16.1.7 (CVE-2026-27979, CVE-2026-27980, CVE-2026-29057)
-- Website rebuilt on Next.js 16 App Router with comprehensive a11y, SEO, and performance audit
-- Lighthouse Desktop: 100 Performance / 100 Accessibility / 100 SEO (maintained)
-- CI: Vercel deployment working-directory bug fixed (doubled path `website/website/`)
-
-### Deprecated
-- `parser.Parse([]token.Token)` — use `ParseFromModelTokens` instead
-- `ParseFromModelTokensWithPositions` — consolidated into `ParseFromModelTokens`
-- `ConversionResult.PositionMapping` — always nil, will be removed in v2
-
-### Fixed
-- Production playground WASM 404 (CI working-directory path doubling)
-- WASM service worker cache versioning
-- Broken `.md` relative links in docs → `/docs/` URL paths
-- JSON-LD BreadcrumbList and Article markup on docs pages
-- Horizontal overflow at 320–390px viewport
-- Keyboard accessibility (tabIndex) on scrollable code blocks
-
-## [1.12.1] - 2026-03-15 — Website Performance & Mobile Optimization
-
-### Improved
-- Lighthouse Desktop: 100 Performance, 100 Accessibility, 100 SEO
-- Lighthouse Mobile: 94 Performance, 100 Accessibility, 100 SEO
-- CLS reduced from 0.382 to 0 (removed stats animation, added image dimensions, font-size-adjust)
-- FCP improved from 2.7s to 2.0s on mobile (self-hosted fonts via @fontsource)
-- LCP improved from 3.0s to 2.4s on mobile
-- Self-hosted fonts eliminate external Google Fonts request
-- AnalyzeTab lazy-loaded via React.lazy() (328KB -> 3.4KB initial chunk)
-- WebP logo (7KB vs 134KB PNG)
-- Non-blocking font loading with preload/swap pattern
-
-### Fixed
-- 20 mobile responsiveness fixes (touch targets, overflow, responsive layout)
-- Design consistency (unified cards, buttons, code blocks, padding across all pages)
-- WCAG contrast (text-slate-500 -> text-slate-400 for readable text)
-- Navbar backdrop-blur for visual separation from hero
-- OFL-1.1 license added to CI allow-list for fontsource packages
-
-### Changed
-- README redesigned from 1,209 to 215 lines with visual feature grid
-- Emdashes replaced with hyphens across 122 files
-
-## [1.12.0] - 2026-03-15 — Custom Domain & Remote MCP Server
-
-### Added
-- Custom domain `gosqlx.dev` for the product website
-- Custom domain `mcp.gosqlx.dev` for the remote MCP server
-- Remote MCP server deployed on Render with smart 3-layer rate limiting
-- Rate limiter: tiered IP limits, adaptive load scaling, tool-aware cost weighting
-- Handler() and Cfg() methods on MCP Server for middleware composition
-- Health endpoint at `/health` with version info
-- Dockerfile for containerized MCP server deployment
-- render.yaml blueprint for Render deployment
-- GitHub Actions workflow for MCP server deployment
-
-### Changed
-- Website migrated from `ajitpratap0.github.io/GoSQLX/` to `gosqlx.dev`
-- MCP server accessible at `mcp.gosqlx.dev` (previously local-only)
-- All documentation URLs updated to use custom domains
-
-### Fixed
-- Website audit: 19 fixes across performance, security, accessibility, design, QA
-- Lazy WASM loading on homepage (static preview, load on interaction)
-- SEO: sitemap, robots.txt, structured data, Twitter cards, RSS feed
-
-## [1.11.1] - 2026-03-15 — Website Polish & SEO
-
-### Fixed
-- WASM loading race condition and format parsing in playground
-- CSP blocking Astro inline scripts (added unsafe-inline to script-src)
-- Base path trailing slash for WASM asset loading
-- 19 website audit fixes: broken doc links, mobile layout, accessibility, design tokens
-- Hero playground output height and AnalyzeTab CSS conflict
-
-### Improved
-- Lazy WASM loading: homepage shows static preview, loads WASM only on user interaction
-- Download progress bar for WASM in playground
-- Typography: IBM Plex Mono headings, Instrument Sans body
-- Hero section: gradient glow effects, gradient headline text
-- Feature cards: SVG icons replacing emojis, hover glow effects
-- Code examples: Go syntax highlighting with colored spans
-- SEO: sitemap, robots.txt, JSON-LD structured data, Twitter cards, RSS feed
-- Accessibility: ARIA tab roles, keyboard focus styles, semantic landmarks
-- Design tokens: consistent color system replacing raw hex values
-
-## [1.11.0] - 2026-03-14 — Product Website with WASM Playground
-
-### Added
-- Full product website built with Astro, React, and Tailwind CSS
-- Interactive WASM-powered SQL playground with 4 tabs (AST, Format, Lint, Analyze)
-- Documentation hub rendering 32+ existing markdown docs with sidebar navigation
-- Blog/release notes auto-generated from CHANGELOG.md
-- VS Code extension page with install instructions
-- Benchmarks page with performance data
-- GitHub Actions deployment to GitHub Pages
-- gosqlxAnalyze WASM function for security + optimization analysis
-- Dialect parameter support for all WASM functions
-
-## [1.10.4] - 2026-03-14 — AST-based LSP Formatting
-
-### Fixed
-- LSP formatting now uses the full AST-based formatter instead of basic line indentation
-
-## [1.10.3] - 2026-03-14 — LSP --stdio compatibility
-
-### Fixed
-- Accept --stdio flag in gosqlx lsp command (required by vscode-languageclient)
-- Allow empty executablePath in config validation (uses bundled binary fallback)
-
-## [1.10.2] - 2026-03-14 — VS Code Extension Fix
-
-### Fixed
-- Include node_modules in VSIX package (vscode-languageclient was missing)
-- Add VS Code Marketplace badge and installation section to README
-
-## [1.10.1] - 2026-03-13 — VS Code Marketplace Publishing
-
-### ✨ New Features
-- **VS Code Extension on Marketplace**: Extension now published with bundled platform-specific binaries
-  - 5 platforms: linux-x64, linux-arm64, darwin-x64, darwin-arm64, win32-x64
-  - Smart binary resolution: bundled → user setting → PATH fallback
-  - Automated CI publishing on every GoSQLX release tag
-
----
-
-## [1.10.0] - 2026-03-13 — MCP Server
-
-### ✨ New Features
-- **MCP Server** (`pkg/mcp/`, `cmd/gosqlx-mcp/`): All GoSQLX SQL capabilities as Model Context Protocol tools over streamable HTTP
-  - 7 tools: `validate_sql`, `format_sql`, `parse_sql`, `extract_metadata`, `security_scan`, `lint_sql`, `analyze_sql`
-  - Optional bearer token auth via `GOSQLX_MCP_AUTH_TOKEN`
-  - `analyze_sql` fans out all 6 tools concurrently via `sync.WaitGroup`
-  - Multi-dialect validation: postgresql, mysql, sqlite, sqlserver, oracle, snowflake, generic
-
-### 📝 Documentation
-- `docs/MCP_GUIDE.md` — comprehensive MCP server guide
-- `README.md` — MCP feature bullet, installation block, docs table entry
-- `docs/ARCHITECTURE.md` — MCP in application layer diagram, new MCP Architecture section
-- `docs/API_REFERENCE.md` — pkg/mcp package docs
-- `docs/CONFIGURATION.md` — MCP env vars reference
-- Go version references updated from 1.21+ to 1.23+ (required by mark3labs/mcp-go)
-
-### 🔧 Build
-- Go minimum bumped to 1.23.0 (required by `github.com/mark3labs/mcp-go v0.45.0`)
-- Taskfile: `mcp`, `mcp:build`, `mcp:test`, `mcp:install` tasks added
-
----
-
-## [1.9.3] - 2026-03-08 — License Detection Fix
-
-### 🐛 Bug Fixes
-- Replace LICENSE files with exact official Apache 2.0 text for pkg.go.dev detection (PR #356)
-- Fix cobra command version string consistency (PR #354)
-- Fix remaining 1.9.0 version references in doc comments (PR #355)
-
-### 📝 Note
-v1.9.2 was cached by the Go module proxy before the LICENSE fix landed,
-so pkg.go.dev could not detect the license. This release ensures the
-corrected LICENSE is served for `go get` users.
-
----
-
-## [1.9.2] - 2026-03-08 — Documentation, Community Health & License Fixes
-
-### 📚 Documentation (PR #351)
-- Fix pkg.go.dev license detection (Apache-2.0 now properly detected)
-- Comprehensive doc improvements across the project
-
-### 🌍 Community (PR #350)
-- Open-source health files (CONTRIBUTING.md, CODE_OF_CONDUCT.md, SECURITY.md, etc.)
-- LLM discovery metadata (llms.txt, llms-full.txt)
-- SEO improvements for project discoverability
-
-### 🐛 Bug Fixes (PR #352)
-- Fix leading blank line in vscode-extension/LICENSE
-
----
-
-## [1.9.0] - 2026-02-28 - SQLite PRAGMA, Tautology Detection & 19 Post-UAT Fixes
-
-19 actionable bugs fixed (PR #348) — 3 new capabilities, 8 parser fixes,
-5 CLI output bugs, 3 CLI UX improvements, 2 security scanner improvements.
-
-### Highlights
-- SQLite PRAGMA statement fully implemented (bare, arg, and assignment forms)
-- WITHOUT ROWID support in CREATE TABLE
-- Tautology injection detection (1=1, 'a'='a', OR TRUE) → CRITICAL
-- UNION false-positive eliminated: generic UNION is now HIGH, not CRITICAL
-- lint command usable as CI gate (exits 1 on any violation)
-- token_count, Query Size, CTE output, and SELECT indentation all fixed
-
-### ✨ Features
-[DIALECT-3] SQLite PRAGMA parsing — PragmaStatement AST node + pragma.go parser
-[DIALECT-4] SQLite WITHOUT ROWID on CREATE TABLE; reserved keywords as DDL column names
-[SEC-1]     Tautology detection in ScanSQL(): numeric/string/identifier/OR TRUE patterns
-
-### 🐛 Bug Fixes
-[ERR-1]     E1009 ErrCodeUnterminatedBlockComment replaces generic E1002 for /* ... */
-[DIALECT-1] MySQL backtick-quoted reserved words now parsed as identifiers
-[DIALECT-2] SQL Server bracket-quoted reserved words now parsed as identifiers
-[CORE-1]    KEY/INDEX/VIEW reserved keywords now valid in qualified identifiers (a.key)
-[CORE-2]    NATURAL JOIN stores type "NATURAL" not "NATURAL INNER"
-[CORE-3]    OVER <window_name> (bare name, no parens) now supported per SQL:2003 §7.11
-[CLI-1/2]   token_count uses actual tokenizer output count
-[CLI-3]     analyze Query Size shows real character and line counts
-[CLI-4]     format first SELECT column is now correctly indented
-[CLI-5]     parse output includes has_with/cte_count for CTE queries
-[CLI-6]     validate no longer prints usage block on domain errors
-[CLI-7]     lint exits 1 when any violation found (usable as CI gate)
-[CLI-8]     validate output standardized to ✅/❌
-
-### 🔒 Security
-[SEC-2]     UNION detection split: PatternUnionInjection (CRITICAL, system tables +
-            NULL padding) and PatternUnionGeneric (HIGH, generic UNION SELECT)
-            — eliminates false-positive CRITICAL on legitimate application queries
-
----
-
-## [1.8.0] - 2026-02-24 - Multi-Dialect Engine, Query Transform API, WASM Playground & Token Type Overhaul
-
-This release represents the largest update since v1.0.0 with **74 commits** across 30+ PRs. It introduces a dialect-aware parsing engine with full MySQL syntax support, a programmatic Query Transform API, WebAssembly browser playground, comment-preserving formatter, AST-to-SQL serialization, and completes a multi-phase token type refactor that delivers ~50% faster parsing.
-
-### Highlights
-- **Dialect Mode Engine**: Thread SQL dialect through tokenizer and parser with `ParseWithDialect()` / `--dialect` CLI flag
-- **MySQL Syntax Support**: SHOW, DESCRIBE, REPLACE INTO, ON DUPLICATE KEY UPDATE, LIMIT offset/count, GROUP_CONCAT with SEPARATOR, MATCH AGAINST, REGEXP/RLIKE
-- **Query Transform API**: Programmatic SQL rewriting — add WHERE clauses, columns, JOINs, pagination, rename tables via composable rules
-- **WASM Playground**: Browser-based SQL parsing, formatting, linting, and validation via WebAssembly
-- **Comment Preservation**: SQL comments survive parse-format round-trips
-- **AST-to-SQL Serialization**: `SQL()` methods on all AST nodes enable full roundtrip support
-- **Token Type Overhaul (BREAKING)**: Legacy string-based `token.Type` removed; all token comparisons now use O(1) integer operations (~50% faster parsing)
-- **AST-based Formatter**: Configurable SQL formatter with CompactStyle/ReadableStyle presets and keyword casing options
-- **DDL Formatters**: Format() methods for ALTER TABLE, CREATE INDEX/VIEW, DROP, TRUNCATE and more
-- **Error Recovery**: Multi-error parsing with `ParseWithRecovery()` for IDE-quality diagnostics
-- **Dollar-Quoted Strings**: PostgreSQL `$$body$$` and `$tag$body$tag$` tokenizer support
-- **~50% Faster Parsing**: Token type unification eliminates string comparisons on all hot paths
-
----
-
-### ✨ Features
-
-#### Dialect Mode Engine (PR #315, closes #249 Phase 1)
-- `tokenizer.NewWithDialect(dialect)` constructor for dialect-aware keyword recognition
-- `tokenizer.SetDialect(dialect)` to reconfigure pooled tokenizers
-- `parser.WithDialect(dialect)` parser option
-- `parser.ParseWithDialect(sql, dialect)` / `ValidateWithDialect(sql, dialect)` convenience functions
-- `ParseBytesWithDialect` / `ValidateBytesWithDialect` byte-slice variants
-- CLI `--dialect` flag for `validate` and other commands
-- Defaults to PostgreSQL for backward compatibility
-
-#### MySQL Syntax Support (PR #316, closes #249 Phase 2)
-- **LIMIT offset, count**: MySQL-style `LIMIT 10, 20` (offset first, then count)
-- **ON DUPLICATE KEY UPDATE**: MySQL upsert syntax for INSERT statements
-- **SHOW statements**: `SHOW TABLES`, `SHOW DATABASES`, `SHOW CREATE TABLE x`
-- **DESCRIBE/EXPLAIN**: Table description commands
-- **REPLACE INTO**: MySQL-specific insert-or-replace statement
-- **UPDATE/DELETE with LIMIT**: MySQL extension for limiting affected rows
-- **INTERVAL number unit**: MySQL-style `INTERVAL 30 DAY` (in addition to PostgreSQL's `INTERVAL '30 days'`)
-- **IF()/REPLACE() functions**: Keywords usable as function names in MySQL mode
-- **GROUP_CONCAT**: With ORDER BY and SEPARATOR clause support
-- **MATCH AGAINST**: Full-text search expressions
-- **REGEXP/RLIKE**: Regular expression operators
-- New AST nodes: `ShowStatement`, `DescribeStatement`, `ReplaceStatement`
-- New token types: `TokenTypeShow`, `TokenTypeDescribe`, `TokenTypeExplain`
-- 30 MySQL test data files, 15+ unit tests
-
-#### Query Rewriting/Transform API (PR #285, closes #247)
-- New `pkg/transform/` package for programmatic SQL modification via AST manipulation
-- **WHERE**: `AddWhere`, `RemoveWhere`, `ReplaceWhere`, `AddWhereFromSQL`
-- **Columns**: `AddColumn`, `RemoveColumn`, `ReplaceColumn`, `AddSelectStar`
-- **JOINs**: `AddJoin`, `RemoveJoin`, `AddJoinFromSQL`
-- **Tables**: `ReplaceTable`, `AddTableAlias`, `QualifyColumns`
-- **LIMIT/OFFSET**: `SetLimit`, `SetOffset`, `RemoveLimit`, `RemoveOffset`
-- **ORDER BY**: `AddOrderBy`, `RemoveOrderBy`
-- `Rule` interface with `Apply(stmt)` and `RuleFunc` adapter for composable rule chaining
-- 5 documented examples: multi-tenant filtering, column projection, JOIN injection, pagination, table migration
-- 28 tests across 6 test files
-
-#### Comment Preservation in AST and Formatter (PR #311, closes #275)
-- `models.Comment` type for representing SQL comments with position information
-- Tokenizer captures line (`--`) and block (`/* */`) comments during tokenization
-- AST stores captured comments and emits them during formatting
-- Formatter preserves comments through parse-format round-trips
-- AST pool properly resets comments on release
-
-#### WASM Build + Web Playground (PR #309, closes #226)
-- WebAssembly build target for browser-based SQL parsing
-- WASM bindings for parse, format, lint, and validate operations
-- Single-page playground with split-pane UI
-- Ready for GitHub Pages deployment
-
-#### AST-to-SQL Serialization with Roundtrip Support (PR #234, closes #221)
-- `SQL()` methods on all AST node types: SELECT, INSERT, UPDATE, DELETE, CREATE TABLE/INDEX/VIEW, ALTER TABLE, DROP, TRUNCATE, MERGE, CTEs, set operations
-- Expression serialization: Binary, Unary, CASE, CAST, BETWEEN, IN, EXISTS, IS NULL, LIKE, subqueries, function calls, EXTRACT, POSITION, SUBSTRING, INTERVAL
-- Clause serialization: WHERE, JOIN, ORDER BY, GROUP BY, HAVING, LIMIT, OFFSET, FETCH, FOR UPDATE, window functions, DISTINCT ON, LATERAL, RETURNING, ON CONFLICT
-- 29 roundtrip tests verifying `parse(sql).SQL()` → parse again → idempotent
-
-#### AST-based SQL Formatter with Style Presets (PR #265, closes #244)
-- `FormatOptions` struct with configurable indent style (spaces/tabs), indent width, keyword case (upper/lower/preserve), line width
-- **CompactStyle**: Minimal whitespace, single-line output, preserved keyword case
-- **ReadableStyle**: Indented, keywords uppercase, one clause per line, semicolons
-- `gosqlx.Format()` updated to use AST-based formatting
-- 12 tests covering both styles, keyword casing, roundtrip verification, all major statement types
-
-#### DDL Statement Formatters (PR #284, closes #271)
-- `Format()` methods for: AlterTableStatement (ADD/DROP COLUMN, constraints, multi-action), CreateIndexStatement (UNIQUE, IF NOT EXISTS, USING, WHERE), CreateViewStatement (OR REPLACE, TEMPORARY), CreateMaterializedViewStatement (TABLESPACE, WITH DATA), RefreshMaterializedViewStatement (CONCURRENTLY), DropStatement (IF EXISTS, CASCADE/RESTRICT), TruncateStatement (RESTART/CONTINUE IDENTITY)
-- 23 new tests covering compact and readable styles
-
-#### Error Recovery for Multi-Error Parsing (PR #236, closes #218)
-- Parser error recovery: synchronizes to next statement on error and continues parsing
-- Returns partial AST with all collected errors for IDE-quality diagnostics
-
-#### ParseWithRecovery API + LSP Integration (PR #264, closes #245)
-- `gosqlx.ParseWithRecovery()` high-level API returning partial AST and all errors
-- LSP `validateDocument` upgraded to use `ParseWithRecovery` for multi-error diagnostics
-- 8 new LSP functional tests covering diagnostics, completion, and hover
-
-#### Dollar-Quoted String Support (PR #233, closes #217)
-- PostgreSQL `$$body$$` and `$tag$body$tag$` syntax in tokenizer
-- Handles empty tags, named tags, nesting, multiline, unterminated errors
-- Security scanner strips dollar-quoted content to prevent bypass and false positives
-- 13 tokenizer + 5 security tests
-
-#### Schema-Aware Validation Package (PR #209, closes #82)
-- `pkg/schema/` with constraint validation: NOT NULL checking for INSERT/UPDATE
-- Type compatibility checking for INSERT values vs column types
-- Foreign key integrity validation
-- Object pooling for validation maps; case-insensitive table/column lookups
-
-#### Query Optimization Engine (PR #210, closes #81)
-- `pkg/advisor/` (renamed from `pkg/optimizer/` in PR #261) with 12 optimization rules
-- Rules OPT-001 through OPT-012: SELECT * detection, missing WHERE, Cartesian products, DISTINCT overuse, subquery in WHERE, OR in WHERE, leading wildcard LIKE, function on indexed column, N+1 query detection, index recommendations, join order optimization, query cost estimation
-- CLI command `gosqlx optimize` with text/JSON output
-- Complexity scoring and query classification
-
-#### Snowflake Dialect Support (PR #211)
-- Snowflake dialect keyword detection and support
-- Multi-dialect detection engine with weighted scoring
-- Dialect-specific keyword sets for Snowflake, PostgreSQL, MySQL, SQL Server, Oracle, SQLite
-
-#### Python Bindings Foundation (PR #208, closes #75)
-- CGo shared library (`pkg/cbinding/`) for FFI integration
-- Python package `pygosqlx` with parse, validate, format, extract_tables APIs
-- Thread-safe and memory-safe via ctypes FFI
-
-#### GitHub Action for SQL Lint + Validation (PRs #237, #259, closes #223, #242)
-- GitHub Action published to marketplace as **GoSQLX Lint Action**
-- Inputs: `sql-files`, `rules`, `severity`, `config`, `timeout`
-- PR annotations (`::error`, `::warning`), SARIF output support
-- Rewritten in Go as `gosqlx action` subcommand (PR #310, closes #251) for better error handling
-
-#### Public Formatter Package (PR #307)
-- `pkg/formatter/` with clean public API: `formatter.New(opts).Format(sql)` and `formatter.FormatString(sql)`
-
-#### VSCode Extension + Editor LSP Docs (PR #263, closes #246)
-- Updated VSCode extension for marketplace publishing
-- Added Neovim and JetBrains LSP configuration documentation
-
-#### Replace DebugLogger with slog (PR #262, closes #224)
-- Custom `DebugLogger` interface replaced with Go standard `log/slog` (Go 1.21+)
-- `SetLogger(*slog.Logger)` method replaces `SetDebugLogger`
-- Structured debug logging guarded by level checks (zero cost when disabled)
-
----
-
-### 🐛 Bug Fixes
-
-#### Batch 1 — Critical Bug Fixes (PR #304, closes #288, #289, #291)
-- **INSERT ... SELECT**: Parser now accepts `INSERT INTO ... SELECT` in addition to `INSERT INTO ... VALUES` with UNION support
-- **Non-zero exit codes**: `format` and `lint` CLI commands now return non-zero exit codes on failure
-- **SetLimit validation**: Added test coverage for negative values and zero
-
-#### Batch 2 — UX/Consistency Fixes (PR #305, closes #290, #292, #294, #295)
-- **Consistent inline SQL handling** for format/validate/lint commands
-- **RemoveColumn** now returns error for missing columns instead of silent no-op
-- **TTY detection**: CLI shows help instead of hanging when no input is piped
-- **Trailing newline** added to format output
-- Narrowed `InsertStatement.Query` to `QueryExpression` interface
-- Named `Formatter` interface replaces ad-hoc type assertions
-
-#### Batch 3 — Parser Strictness (PR #306, closes #296, #300)
-- `SELECT FROM users` (missing column list) now returns error
-- `SELECT * FROM users WHERE` (incomplete WHERE) now returns error
-- `SELECT * FROM` (missing table name) now returns error
-- `SELECT * FROM t1, t2` comma-separated tables now parse correctly
-- `WithStrictMode()` parser option that rejects empty statements between semicolons
-
-#### Batch 4 — Enhancements (PR #307, closes #273, #293, #297, #298, #299)
-- **validate --check** quiet mode: `--check` alias for `--quiet`, only exit code produced
-- **Wide SELECT proven O(n)**: Benchmark confirmed linear scaling (100→5000 columns)
-- Pre-allocated columns/groupBy slices to reduce allocations
-- Benchmark CI job fix: added `-run=^$` to skip regular tests, `-timeout=5m` safety net
-- Additional UPSERT edge case test coverage
-
-#### Architect Review Quick Wins (PR #312)
-- Fixed `lintFile` ignoring `--rules` flag (functional bug)
-- Added WASM build verification to CI
-- Expanded golangci-lint config with misspell, gocritic checks
-
-#### Other Fixes
-- Fixed flaky `TestParseContext_Timeout` on Windows (PR #266)
-- Consolidated `UpdateStatement` dual fields (PR #229, closes #216)
-- Updated schema package to use `Assignments` instead of removed `Updates` field (PR #240)
-- Removed legacy build tags for govet CI fix (PR #239)
-
----
-
-### ⚡ Performance
-
-#### ~50% Faster Parsing via Token Type Unification (PRs #252, #254, #255, #257, #258, #281, #267, #282, #283)
-- All token type checks now use O(1) integer comparison instead of string comparison
-- `matchToken()` migrated to O(1) `matchType()` across all 59 call sites
-- Benchmark results on Apple M4:
-  - SimpleSelect 10 cols: 1542 → 783 ns/op (**49% faster**)
-  - SimpleSelect 100 cols: 9736 → 4843 ns/op (**50% faster**)
-  - SimpleSelect 1000 cols: 83612 → 39487 ns/op (**53% faster**)
-  - SingleJoin: 1425 → 621 ns/op (**56% faster**)
-  - SimpleWhere: 736 → 373 ns/op (**49% faster**)
-
-#### Validate() Fast Path (PR #308, closes #274)
-- Skip full AST construction for validation-only calls
-
-#### ParseBytes Zero-Copy (PR #308, closes #277)
-- Avoid `string([]byte)` allocation in `ParseBytes`
-
-#### Pool TokenConverter (PR #278, closes #269)
-- Eliminate per-call map allocation via sync.Pool
-
-#### Reduced Parser Test Runtime (PR #287, closes #273)
-- Faster test suite execution
-
-#### Full Pipeline Benchmark (PR #231, closes #222)
-- `BenchmarkFullPipeline` covering tokenize→convert→parse for 10 query types
-- `BenchmarkParseError` benchmarking error handling paths
-
----
-
-### 🔧 Refactoring
-
-#### Token Type Unification — Complete (#215, PRs #252, #254, #255, #257, #258, #281, #267, #282, #283)
-- **Phase 1** (PR #252): `TokenType.String()` switch-based implementation, `ParseFromModelTokens()` entry point
-- **Phase 2A** (PR #254): Core parser token infrastructure migration
-- **Phase 2B** (PR #255): Remaining parser files migration
-- **Phase 2C** (PR #257): Test files migration to `models.TokenType`
-- **Phase 3A** (PR #258): `matchToken()` and remaining string Type usage migrated
-- **Phase 3B** (PRs #281, #267): `ConvertTokensForParser` eliminated, `token_converter.go` deleted (~1,100 net lines removed)
-- **Phase 4A** (PR #282): `matchToken()` to O(1) int comparison (~50% faster)
-- **Phase 4B** (PR #283): **BREAKING** — Legacy `token.Type` string system removed, `ModelType` renamed to `Type`, net -1,680 lines
-
-#### Split cmd/ Package into Sub-Packages (PR #314)
-- Extracted `cmd/gosqlx/internal/lspcmd/`, `actioncmd/`, `optimizecmd/`, `cmdutil/`
-- Each sub-package exports `NewCmd()` returning `*cobra.Command`
-- Pure structural refactor, no behavior changes
-
-#### Rename pkg/optimizer → pkg/advisor (PR #261, closes #243)
-- Better reflects static analysis nature (pattern-matching rules, not query optimization)
-
-#### Replace DebugLogger with slog (PR #262, closes #224)
-- Replaces custom interface with Go standard `log/slog`
-
-#### Resolve Remaining TODOs (PR #260, closes #248)
-- Cleaned up tracked TODO items across the codebase
-
----
-
-### 🔒 Security
-
-#### Enhanced Security Scanner (PR #308, closes #276)
-- LIKE injection detection patterns
-- Blind injection detection (time-based, boolean-based)
-- Enhanced tautology detection
-- Rule registry architecture for extensible pattern matching
-- Dollar-quoted string stripping prevents bypass and false positives (PR #233)
-
----
-
-### 📦 CI/CD
-
-- Consolidated CI workflows and updated action versions (PR #286)
-- Re-enabled errcheck, govet, staticcheck linters (PR #235, closes #219)
-- Lowered Go version requirement to 1.21+ (PR #228, closes #213)
-- Added dedicated `-race` test CI job (PR #313)
-- Added WASM build verification to CI (PR #312)
-- Expanded golangci-lint config with misspell, gocritic (PR #312)
-- GitHub Action rewritten in Go for reliability (PR #310, closes #251)
-
----
-
-### 📚 Documentation
-
-- Fixed README accuracy issues and updated for v1.7.0 (PR #207)
-- Added VSCode extension and editor LSP setup documentation (PR #263)
-- 5 documented transform API examples in `examples/transform/`
-- Added `ACTION_README.md` for GitHub Action usage
-
----
-
-### ⚠️ Breaking Changes
-
-#### Token Type System Overhaul (PR #283, closes #215)
-
-The legacy string-based `token.Type` system has been removed entirely. This is a breaking change for code that directly references the old string-based token types.
-
-```go
-// Before (v1.7.0 — string-based):
-tok := token.Token{Type: token.SELECT, ModelType: models.TokenTypeSelect, Literal: "SELECT"}
-if tok.Type == token.SELECT { ... }
-
-// After (v1.8.0 — int-based):
-tok := token.Token{Type: models.TokenTypeSelect, Literal: "SELECT"}
-if tok.Type == models.TokenTypeSelect { ... }
-```
-
-**What changed:**
-- Removed `type Type string` from `pkg/sql/token`
-- Removed `Type` (string) field from `token.Token` struct
-- Renamed `ModelType` field to `Type` in `token.Token` (now `models.TokenType` int)
-- Removed all string-based token constants (`token.SELECT`, `token.FROM`, etc.)
-- Removed `stringTypeToModelType` bridge map and `normalizeTokens()`
-
-**Who is affected:** Only users who directly access `token.Token` fields or use string-based token constants from `pkg/sql/token`. Users of the high-level `gosqlx.Parse()` / `gosqlx.Validate()` API are **not affected**.
-
-See [Migration Guide](https://github.com/ajitpratap0/GoSQLX/blob/main/docs/MIGRATION.md) for detailed migration instructions.
-
----
-
-### 🧪 Testing
-
-- Fuzz testing for parser, security scanner, and formatter (PR #279, closes #270)
-- AST and models test coverage boost (PR #280, closes #268)
-- Negative parser test suite with pool contamination tests (PR #232, closes #220)
-- Real-world SQL test corpus: TPC-H, TPC-DS, ORM patterns (PR #238, closes #225)
-- Parser fuzz tests (PR #230, closes #214)
-- Parser coverage improved from 79.8% to 84.7% (PR #206)
-- gosqlx package coverage improved from 71.6% to 84.0% (PR #313)
-- Added comprehensive MySQL test suite with 30 test data files (PR #316)
-
----
-
-### 🔄 License
-
-- Relicensed from AGPL to **Apache License 2.0** (PR #227, closes #212)
-
----
-
-## [1.7.0] - 2026-02-12 - Parser Enhancements: Schema-Qualified Names, Array/Regex Operators & SQL Standards
-
-This release delivers 9 commits with major parser enhancements across 4 feature batches, 2 critical bug fixes, and comprehensive test improvements. Schema-qualified table names (`schema.table`) now work across all statement types, and the parser gains support for ARRAY constructors, regex operators, INTERVAL expressions, FETCH/FOR UPDATE, multi-row INSERT, PostgreSQL UPSERT, type casting, and positional parameters.
-
-### Highlights
-- **Schema-Qualified Names**: `schema.table` and `db.schema.table` support in SELECT, INSERT, UPDATE, DELETE, CREATE, DROP, TRUNCATE, JOIN (Fixes #202)
-- **Double-Quoted Identifiers**: ANSI SQL quoted identifiers in all DML/DDL statements (#200, #201)
-- **Parser Batches 5-8**: ARRAY constructors, WITHIN GROUP, JSONB operators, INTERVAL, FETCH, FOR UPDATE, multi-row INSERT, UPSERT, type casting (`::` operator), positional parameters (`$1`), array subscript/slice, regex operators, BETWEEN tests
-- **Test Coverage**: 30+ new test cases for schema qualification, tuple IN expressions, quoted identifiers
-
----
-
-### Added - Parser Enhancements Batch 5 (PR #187)
-
-#### ARRAY Constructor Syntax (#182)
-- `ARRAY[1, 2, 3]` constructor expression parsing
-- Nested arrays: `ARRAY[ARRAY[1,2], ARRAY[3,4]]`
-- Empty arrays: `ARRAY[]`
-
-#### WITHIN GROUP Ordered-Set Aggregates (#183)
-- `PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY salary)` syntax
-- Supports PERCENTILE_DISC, MODE, and other ordered-set aggregates
-- Added `WithinGroup` field to `FunctionCall` AST
-
-#### JSONB Operators Enhancement
-- Concatenation operator: `||` for JSONB
-- Delete operators: `-` (key delete), `#-` (path delete)
-- All 10 JSON/JSONB operators fully supported
-
----
-
-### Added - Parser Enhancements Batch 6 (PR #196)
-
-#### PostgreSQL UPSERT / ON CONFLICT (#193)
-- `INSERT ... ON CONFLICT (columns) DO NOTHING` syntax
-- `INSERT ... ON CONFLICT (columns) DO UPDATE SET ...` syntax
-- `ON CONFLICT ON CONSTRAINT constraint_name` variant
-- Added `OnConflict` AST node with target columns, constraint, and update actions
-
-#### PostgreSQL Type Casting (#188)
-- `expr::type` operator syntax (e.g., `'123'::INTEGER`, `column::TEXT`)
-- Chained casts: `value::TEXT::VARCHAR(50)`
-- Parameterized types: `name::VARCHAR(100)`
-- Array types: `tags::TEXT[]`
-- All standard data types supported
-
-#### Positional Parameters (#195)
-- `$1`, `$2`, `$N` parameter placeholders
-- Works in all expression contexts (WHERE, SELECT, VALUES, etc.)
-
----
-
-### Added - Parser Enhancements Batch 7 (PR #197)
-
-#### INTERVAL Expressions
-- `INTERVAL '1 year'`, `INTERVAL '30 days'` syntax
-- Time intervals: `INTERVAL '2 hours 30 minutes'`
-- Added `IntervalExpression` AST node
-
-#### FETCH FIRST/NEXT Enhancements
-- Extended FETCH clause with additional syntax variants
-- Better SQL-99 compliance for OFFSET-FETCH patterns
-
-#### FOR UPDATE / FOR SHARE (SQL:2003)
-- `SELECT ... FOR UPDATE` row-level locking
-- `SELECT ... FOR SHARE` shared locking
-- `FOR UPDATE OF table_name` targeted locking
-- `FOR UPDATE NOWAIT` / `FOR UPDATE SKIP LOCKED`
-- Added `ForClause` AST node
-
-#### Multi-row INSERT (#179)
-- `INSERT INTO t VALUES (1, 'a'), (2, 'b'), (3, 'c')` syntax
-- Updated `InsertStatement.Values` to `[][]Expression` for multi-row support
-
----
-
-### Added - Parser Enhancements Batch 8 (PR #198)
-
-#### Array Subscript and Slice (#180, #190)
-- `array[1]` subscript access
-- `array[1:3]` slice syntax
-- Chained access: `matrix[1][2]`
-- Added `ArraySubscriptExpression` AST node
-
-#### Regex Operators (#191)
-- `~` case-sensitive match
-- `~*` case-insensitive match
-- `!~` case-sensitive not match
-- `!~*` case-insensitive not match
-
-#### BETWEEN Expression Tests
-- Comprehensive test suite for BETWEEN with complex expression bounds
-
----
-
-### Fixed
-
-#### Schema-Qualified Table Names (#202, PR #204)
-- `SELECT * FROM schema.table_name` now parses correctly (was: E2002 error)
-- Added `parseQualifiedName()` helper supporting up to 3-part names (`db.schema.table`)
-- Applied to: SELECT FROM, JOIN, INSERT INTO, UPDATE, DELETE FROM, CREATE TABLE/VIEW/INDEX, DROP, TRUNCATE, REFRESH MATERIALIZED VIEW
-- Removed "Schema-Qualified Table Names" from known parser limitations
-- Enabled `TestExtractTablesQualified_WithSchema` with 6 test cases
-- 24 new parser tests in `schema_qualified_test.go`
-
-#### Double-Quoted Identifiers in DML/DDL (#200, PR #201)
-- `isIdentifier()` now used instead of `isType(TokenTypeIdentifier)` across all parsers
-- Fixed in: INSERT, UPDATE, DELETE, MERGE, CREATE, DROP, TRUNCATE, REFRESH, CTE, constraints
-- 527 lines of new tests in `double_quoted_identifier_test.go`
-
----
-
-### Improved
-
-#### Documentation (PRs #185, #186)
-- Comprehensive godoc documentation update across all packages
-- Updated docs to reflect v1.6.0 features as available
-
-#### Test Coverage
-- Tuple expressions in IN clause: comprehensive tests (PR #199)
-- Safe type assertions pattern applied across test files
-- Performance regression test baselines updated for CI variability
-
----
-
-### Known Issues (Resolved from v1.6.0)
-
-The following issues from v1.6.0 Known Issues have been resolved:
-- ~~**#179**: Multi-row INSERT VALUES syntax~~ → Fixed in PR #197
-- ~~**#180**: BETWEEN with complex expression bounds~~ → Fixed in PR #198
-- ~~**#181**: Tuple expressions in IN clause~~ → Tests added in PR #199
-- ~~**#182**: PostgreSQL ARRAY constructor syntax~~ → Fixed in PR #187
-- ~~**#183**: WITHIN GROUP ordered set aggregates~~ → Fixed in PR #187
-
-### Remaining Known Issues
-- **#178**: PostgreSQL JSONB existence operators (?, ?|, ?&) in parser (partial - tokenizer supports them)
-- Oracle PL/SQL `CREATE OR REPLACE FUNCTION` not supported (part of #202 report)
-
-## [1.6.0] - 2025-12-09 - Major Feature Release: PostgreSQL Extensions, LSP Server & Developer Tools
-
-This release represents a major milestone with 20+ PRs merged, adding comprehensive PostgreSQL support, a full Language Server Protocol implementation, VSCode extension, and significant performance optimizations.
-
-### Highlights
-- **PostgreSQL Extensions**: LATERAL JOIN, JSON/JSONB operators, DISTINCT ON, FILTER clause, aggregate ORDER BY
-- **Language Server Protocol**: Full LSP server for IDE integration with real-time diagnostics
-- **VSCode Extension**: Official extension with syntax highlighting, formatting, and autocomplete
-- **Performance**: 14x faster token type checking, 575x faster keyword suggestions with caching
-- **Developer Experience**: go-task build system, 10 linter rules, structured error codes
-
----
-
-### Added - PostgreSQL Features (PRs #173-#177)
-
-#### LATERAL JOIN Support (#173)
-- Added `Lateral bool` field to `TableReference` AST node
-- Parser recognizes LATERAL in FROM and JOIN clauses
-- Supports: `LEFT JOIN LATERAL`, `INNER JOIN LATERAL`, `CROSS JOIN LATERAL`
-- CLI formatter properly outputs LATERAL keyword
-
-#### ORDER BY inside Aggregates (#174)
-- Added `OrderBy []OrderByExpression` field to `FunctionCall` AST
-- Supports: STRING_AGG, ARRAY_AGG, JSON_AGG, JSONB_AGG, XMLAGG, GROUP_CONCAT
-- Full modifier support: ASC/DESC, NULLS FIRST/LAST
-- Works with window functions and complex expressions
-
-#### JSON/JSONB Operators (#175)
-- Arrow operators: `->`, `->>` (field access)
-- Path operators: `#>`, `#>>` (path access)
-- Containment: `@>`, `<@` (contains/contained by)
-- Existence: `?`, `?|`, `?&` (key existence checks)
-- Delete: `#-` (delete at path)
-- Proper operator precedence in expression parsing
-- Supports chained operators: `data -> 'a' -> 'b' ->> 'c'`
-
-#### PostgreSQL DISTINCT ON (#171, PR #176)
-- `SELECT DISTINCT ON (column1, column2) ...` syntax
-- Multi-column expression support
-- 8 comprehensive test cases
-
-#### FILTER Clause (SQL:2003 T612, PR #176)
-- `COUNT(*) FILTER (WHERE condition)` syntax
-- Works with all aggregate functions
-- 13 test cases covering edge cases
-
-#### RETURNING Clause (#159, PR #164)
-- PostgreSQL-style RETURNING for INSERT, UPDATE, DELETE
-- Supports: column names, `*`, qualified names, expressions
-- Added `TokenTypeReturning` (379) for RETURNING keyword
-
----
-
-### Added - Language Server Protocol (PRs #128-#129)
-
-#### LSP Server Implementation (CLI-009)
-- JSON-RPC 2.0 protocol handler over stdio
-- `textDocument/didOpen`, `textDocument/didChange`, `textDocument/didClose` - Document sync
-- `textDocument/publishDiagnostics` - Real-time SQL syntax error reporting
-- `textDocument/hover` - Keyword/function documentation (60+ keywords)
-- `textDocument/completion` - SQL autocomplete (100+ keywords, 22 snippets)
-- `textDocument/formatting` - SQL code formatting
-- `textDocument/documentSymbol` - SQL statement outline navigation
-- `textDocument/signatureHelp` - Function signatures (20+ SQL functions)
-- `textDocument/codeAction` - Quick fixes (add semicolon, uppercase keywords)
-- Rate limiting (100 req/sec), content size limits (10MB), document limits (5MB)
-- Incremental document sync for better performance with large files
-- Error position extraction from parser messages
-
-#### Usage
-```bash
-gosqlx lsp              # Start LSP server on stdio
-gosqlx lsp --log /tmp/lsp.log  # With debug logging
-```
-
----
-
-### Added - VSCode Extension (PRs #132, #135)
-
-#### Official GoSQLX Extension
-- Real-time SQL validation via LSP
-- SQL syntax highlighting with comprehensive TextMate grammar
-- SQL formatting with customizable options
-- Intelligent autocomplete for SQL keywords and functions
-- Hover documentation for SQL keywords
-- Multi-dialect support (PostgreSQL, MySQL, SQL Server, Oracle, SQLite)
-
-#### Commands
-- GoSQLX: Validate SQL
-- GoSQLX: Format SQL
-- GoSQLX: Analyze SQL
-- GoSQLX: Restart Language Server
-
-#### Settings
-- `gosqlx.enable`: Enable/disable language server
-- `gosqlx.executablePath`: Path to gosqlx binary
-- `gosqlx.format.indentSize`: Formatting indent size
-- `gosqlx.format.uppercaseKeywords`: Uppercase SQL keywords
-- `gosqlx.dialect`: SQL dialect selection
-
----
-
-### Added - SQL Standards Compliance (PRs #124-#126)
-
-#### Token Type Unification (ARCH-002, PR #124)
-- **120+ new SQL token types** with proper categorization
-- Helper methods: `IsKeyword()`, `IsOperator()`, `IsLiteral()`, `IsDMLKeyword()`, `IsDDLKeyword()`, `IsJoinKeyword()`, `IsWindowKeyword()`, `IsAggregateFunction()`, `IsDataType()`, `IsConstraint()`, `IsSetOperation()`
-- ModelType field for O(1) int-based comparisons
-- **14x faster** token type checking (0.28ns vs 4.9ns)
-- Token range constants for category boundaries
-
-#### FETCH FIRST / OFFSET-FETCH (SQL-99 F861, F862, PR #125)
-- `FETCH FIRST n ROWS ONLY` / `FETCH NEXT n ROWS ONLY`
-- `FETCH FIRST n ROWS WITH TIES` (preserves ties in sort order)
-- `FETCH FIRST n PERCENT ROWS ONLY` (percentage-based limiting)
-- `OFFSET n ROWS` combined with FETCH clause
-- Added `FetchClause` AST node
-
-#### TRUNCATE TABLE (SQL:2008, PR #126)
-- Basic syntax: `TRUNCATE [TABLE] table_name`
-- Multiple tables: `TRUNCATE TABLE t1, t2, t3`
-- Identity behavior: `RESTART IDENTITY` / `CONTINUE IDENTITY`
-- Cascade behavior: `CASCADE` / `RESTRICT`
-- Added `TruncateStatement` AST node
-
-#### MATERIALIZED CTE Support (PR #129)
-- `WITH cte AS MATERIALIZED (...)` syntax
-- `WITH cte AS NOT MATERIALIZED (...)` syntax
-- PostgreSQL-compatible optimization hints
-
----
-
-### Added - Parser Enhancements (PRs #162-#164, #176)
-
-#### Column Constraints (PR #163, #146)
-- Column constraints: PRIMARY KEY, NOT NULL, NULL, UNIQUE, DEFAULT, CHECK, REFERENCES, AUTO_INCREMENT
-- Table-level constraints: PRIMARY KEY, FOREIGN KEY, UNIQUE, CHECK with CONSTRAINT name
-- Parameterized types: VARCHAR(100), DECIMAL(10,2), CHAR(50)
-- Referential actions: ON DELETE/UPDATE CASCADE, SET NULL, SET DEFAULT, RESTRICT, NO ACTION
-
-#### Derived Tables / Subqueries in FROM (#148, PR #163)
-- `(SELECT ...) AS alias` in FROM clause
-- Support in JOIN clauses
-- Full nested subquery support
-
-#### Column Aliases with AS Keyword (#160, PR #163)
-- Added `AliasedExpression` AST type
-- Preserves `AS` keyword in formatted output
-
-#### Function Calls in INSERT VALUES (#158, PR #163)
-- NOW(), UUID(), CONCAT(), arithmetic expressions in VALUES
-- Expression-based VALUES parsing
-
-#### Parser Bug Fixes (PR #162)
-- **#142** DISTINCT/ALL keyword support in SELECT
-- **#143** Arithmetic expression operator precedence (+, -, *, /, %)
-- **#144** SQL comments: line (`--`) and block (`/* */`)
-- **#145** Double-quoted identifiers: `"column_name"`
-- **#147** NATURAL JOIN, NATURAL LEFT/RIGHT JOIN
-- **#150** String literal quoting with single quotes
-- **#151** IS NULL / IS NOT NULL formatting
-- **#152** BETWEEN expression formatting
-- **#153** IN expression formatting
-- **#157** Qualified asterisk: `table.*` syntax
-
----
-
-### Added - Linter Rules (PRs #164, #176)
-
-#### 10 Complete Lint Rules
-| Rule | Name | Description | Auto-Fix |
-|------|------|-------------|----------|
-| L001 | Trailing Whitespace | Detects trailing whitespace | Yes |
-| L002 | Mixed Tabs/Spaces | Detects mixed indentation | No |
-| L003 | Consecutive Blank Lines | Detects multiple blank lines | Yes |
-| L004 | Indentation Depth | Warns on excessive nesting (>4 levels) | No |
-| L005 | Line Length | Warns on long lines | No |
-| L006 | Column Alignment | Checks SELECT column alignment | No |
-| L007 | Keyword Case | Enforces uppercase/lowercase keywords | Yes |
-| L008 | Comma Placement | Trailing vs leading comma style | No |
-| L009 | Aliasing Consistency | Detects mixed table aliasing | No |
-| L010 | Redundant Whitespace | Finds multiple consecutive spaces | Yes |
-
----
-
-### Added - Security Scanner (PRs #164, #176)
-
-#### CLI Integration (#154)
-- Integrated `pkg/sql/security` scanner into CLI analyzer
-- Security score adjustments based on finding severity
-- 100% detection rate on injection patterns
-
-#### Detection Patterns
-- Tautology patterns (`'1'='1'`, `OR 1=1`)
-- UNION-based injection
-- Time-based blind injection (SLEEP, WAITFOR DELAY)
-- Comment bypass (`--`, `/**/`)
-- Stacked queries
-- Dangerous functions (xp_cmdshell, LOAD_FILE)
-
----
-
-### Added - Developer Tools (PRs #131, #133, #136)
-
-#### go-task Build System (PR #131)
-- Replaced Makefile with comprehensive Taskfile.yml (420+ lines)
-- 45+ tasks vs original 10 Makefile targets
-- Task namespacing: `build:cli`, `test:race`, `lint:fix`
-- Cross-platform builds (linux, darwin, windows / amd64, arm64)
-- CPU and memory profiling support
-- Fuzz testing integration
-- Security scanning (govulncheck)
-- Development watch mode
-
-#### Structured Error Codes (PR #133)
-- Tokenizer errors: E1001-E1005
-- Parser errors: E2001-E2012
-- Semantic errors: E3001-E3004 (UndefinedTable, UndefinedColumn, TypeMismatch, AmbiguousColumn)
-- All errors include: error codes, location info, helpful hints, doc links
-- CLI JSON output includes `Code` field
-
-#### Unified Configuration Package (PR #133)
-- `pkg/config/` with Config struct
-- File and environment loaders
-- LSP integration
-- 78.6% test coverage
-
-#### Caching System (PR #136)
-- Keyword suggestion cache: **575x speedup** (12.87ns vs 7402ns)
-- Config file cache: **22.5x speedup** (1302ns vs 29379ns)
-- Thread-safe with RWMutex
-- Automatic invalidation on file modification
-
----
-
-### Added - Metrics & Monitoring (PR #129)
-
-#### Comprehensive Metrics System
-- Parser operation metrics (duration, errors, statement counts)
-- AST pool metrics (gets/puts/balance)
-- Statement pool metrics
-- Expression pool metrics
-- Tokenizer pool metrics with hit rate tracking
-- Thread-safe atomic counters
-
----
-
-### Added - Test Coverage (PRs #137, #138)
-
-#### AST Test Coverage to 80%+ (PR #138)
-- DateTimeField.String() covering 44+ cases
-- Parser position tracking infrastructure
-- `ParseWithPositions()` method for position-aware parsing
-- `currentLocation()` helper for accurate error locations
-
-#### AST Interface Tests (PR #137)
-- statementNode() marker methods for all statements
-- expressionNode() marker methods for all expressions
-- TokenLiteral() for 60+ node types
-- Children() with comprehensive branch coverage
-- Coverage improved from 60.7% to 70.1%
-
----
-
-### Improved
-
-#### Performance Optimizations (PR #127)
-- O(1) switch dispatch on ModelType instead of O(n) isAnyType() calls
-- isComparisonOperator() helper with O(1) ModelType switch
-- Buffer pooling for keyword conversion (sync.Pool)
-- ASCII fast-path in skipWhitespace for >99% of cases
-- Parser pooling: GetParser/PutParser via sync.Pool
-- CPU-scaled sustained load tests
-
-#### AST Pool Architecture (PR #129)
-- Iterative cleanup with work queue pattern to prevent stack overflow
-- Added 8 new expression pools (Exists, Any, All, List, Unary, Extract, Position, Substring)
-- MaxCleanupDepth and MaxWorkQueueSize limits
-
-#### Type Assertion Safety (PR #129)
-- Added proper `ok` pattern checking in `alter.go` and `value.go`
-
-#### Race Condition Fixes (PR #129)
-- Fixed data races in metrics.go using atomic operations
-- Fixed race condition in LSP documents.go with defensive copy
-- Fixed race condition in watch.go with RWMutex protection
-
-#### Documentation Cleanup (PR #141)
-- Deleted 4 LLM-generated files (~1,725 lines)
-- Fixed API_REFERENCE.md return types
-- Added 10 missing error codes to ERROR_CODES.md
-- Fixed 50+ broken links and inaccurate references
-
----
-
-### Changed
-
-#### Go Version Update (PR #140)
-- Minimum requirement: Go 1.21+ (was 1.19)
-- Toolchain: Go 1.21+
-- Updated all CI/CD workflows to test against Go 1.21+
-- golangci-lint upgraded to v2.6.2
-
-#### CLI Output Improvements (PR #163)
-- Output file flag (`-o`) now functional for lint and analyze commands
-- MERGE statement formatter with full clause support
-
----
-
-### Fixed
-
-- Critical type assertion panics in ALTER and VALUE parsing (PR #129)
-- Race conditions in concurrent document management (PR #129)
-- LSP hover returning nil instead of empty response (PR #129)
-- Tokenizer negative column numbers in toSQLPosition (PR #129)
-- L004 indentation depth display for depth > 9 (PR #164)
-- CAST keyword missing from tokenizer keywordTokenTypes map (PR #176)
-- || operator test with correct TokenTypeSingleQuotedString (PR #176)
-
----
-
-### Known Issues (Future Enhancements)
-
-The following features were identified during real-world testing and are tracked for future releases:
-- **#178**: PostgreSQL JSONB existence operators (?, ?|, ?&) in parser
-- **#179**: Multi-row INSERT VALUES syntax
-- **#180**: BETWEEN with complex expression bounds
-- **#181**: Tuple expressions in IN clause
-- **#182**: PostgreSQL ARRAY constructor syntax
-- **#183**: WITHIN GROUP ordered set aggregates
-
-## [1.5.1] - 2025-11-15 - Phases 2-3 Test Coverage Completion
-
-### Phase 3 Complete: Token and Tokenizer Coverage Enhancement
-
-**Released - PR #88**
-
-#### Test Coverage Enhancement - Phase 3 (Token, Tokenizer)
-- **Comprehensive Test Suite**: Added 2 new test files with 378 lines of test code
-- **Perfect Token Coverage Achieved**: Token package reaches 100% coverage ⭐
-- **Coverage Achievements**:
-  - Token Package: 59.1% → **100.0%** (+40.9%) - **Perfect Coverage!**
-  - Tokenizer Package: 69.1% → **76.1%** (+7.0%) - **Target Exceeded!**
-- **Zero Race Conditions**: All tests pass with race detection enabled
-
-#### New Test Files Created - Phase 3
-- **pkg/sql/token/coverage_enhancement_test.go** (332 lines)
-  - IsKeyword(), IsOperator(), IsLiteral() - all classification methods
-  - 95+ subtests covering all token types (25 keywords, 7 operators, 6 literals)
-  - Edge cases: empty types, custom tokens, case sensitivity
-  - Token alias testing: EQ/EQUAL, NEQ/NOT_EQ
-  - Method combinations: TRUE/FALSE as both keywords and literals
-- **pkg/sql/tokenizer/coverage_enhancement_test.go** (310 lines)
-  - Buffer pool operations (NewBufferPool, Get, Put, Grow)
-  - Error handling (7 error creation and formatting functions)
-  - Position tracking (Location, AdvanceN)
-  - Tokenizer operations (NewWithKeywords, Reset)
-  - 25+ subtests with comprehensive edge case coverage
-
-#### Combined Phase 1 + Phase 2 + Phase 3 Impact
-- **8 packages** with comprehensive coverage improvements
-- **4,823 lines** of production-grade test code
-- **3 packages at perfect 100% coverage**: Models, Keywords, Token
-- **Zero race conditions** across entire codebase
-- **Production-ready** reliability validated
-
----
-
-### Phase 2 Complete: Keywords, Errors, and AST Coverage Enhancement
-
-**Released - PR #87**
-
-#### Test Coverage Enhancement - Phase 2 (Keywords, Errors, AST)
-- **Comprehensive Test Suite**: Added 3 new test files with 1,351 lines of test code
-- **Perfect Coverage Achieved**: Keywords package reaches 100% coverage
-- **Coverage Achievements**:
-  - Keywords Package: 92.8% → **100.0%** (+7.2%) - Perfect Coverage
-  - Errors Package: 83.8% → **95.6%** (+11.8%) - Exceeded Target
-  - AST Package: 73.7% → **74.4%** (+0.7%) - Marker functions covered
-- **Documentation Cleanup**: Removed 2,538 lines of obsolete/redundant documentation
-- **Archived Historical Docs**: Moved outdated architecture docs to archive with explanation
-
-#### New Test Files Created - Phase 2
-- **pkg/sql/keywords/coverage_enhancement_test.go** (405 lines)
-  - All 5 SQL dialects tested (Generic, MySQL, PostgreSQL, SQLite, Unknown)
-  - Case-sensitive and case-insensitive mode coverage
-  - Edge cases: empty strings, whitespace, special characters
-  - 9 comprehensive test functions
-- **pkg/sql/ast/marker_functions_test.go** (387 lines)
-  - 14 statement types + 16 expression types + 4 ALTER operations
-  - Interface compliance validation
-  - Edge cases with zero-value structs
-  - 5 test functions with 50+ subtests
-- **pkg/errors/coverage_enhancement_test.go** (559 lines)
-  - 9 advanced error builder functions
-  - 5 suggestion helper functions
-  - Integration and edge case validation
-  - 4 test suites with 50+ subtests
-
-#### Documentation Improvements
-- Removed 5 obsolete LLM-generated session summaries (2,538 lines)
-- Archived 2 outdated architecture/performance docs
-- Created `PHASE2_COVERAGE_SUMMARY.md` with comprehensive documentation
-- Added `archive/historical-architecture-docs/README.md` to explain historical context
-
-#### Combined Phase 1 + Phase 2 Impact
-- **6 packages** with comprehensive coverage improvements
-- **4,445 lines** of production-grade test code
-- **Zero race conditions** across entire codebase
-- **Production-ready** reliability validated
-
-## [1.5.0] - 2025-11-15 - Phase 1 Test Coverage Achievement
-
-### Phase 1 Complete: Comprehensive Test Coverage Across CLI, Parser, and Tokenizer
-
-**This release marks a major milestone** in GoSQLX quality assurance with comprehensive test coverage improvements across three critical packages. All Phase 1 coverage targets have been met or exceeded, establishing GoSQLX as production-grade software with extensive test validation.
-
-### Test Coverage Enhancement - Phase 1 Complete (CLI, Parser, Tokenizer)
-- **Comprehensive Test Suite**: Added 7 new test files with 3,094 lines of test code
-- **Triple Coverage Achievement**: Met or exceeded all three coverage targets
-  - CLI Package: 63.3% coverage (exceeded 60% target by 3.3%)
-  - Parser Package: 75.0% coverage (met 75% target exactly)
-  - Tokenizer Package: 76.5% coverage (exceeded 70% target by 6.5%)
-- **CLI Code Refactoring**: Improved maintainability with net reduction of 529 lines
-- **Real-World Integration Testing**: 115+ production SQL queries validated across multiple dialects
-- **Quality Assurance**: All tests pass with race detection enabled, zero race conditions detected
-
-### New Test Files Created - Parser Package
-- **parser_additional_coverage_test.go** (420 lines): Additional statement coverage (CTEs, window functions)
-- **parser_edge_cases_test.go** (450 lines): Edge cases and boundary conditions
-- **parser_error_recovery_test.go** (380 lines): Error recovery and handling
-- **parser_final_coverage_test.go** (350 lines): Final coverage gap filling
-- **parser_targeted_coverage_test.go** (410 lines): Targeted function coverage improvements
-- **error_recovery_test.go** (61 lines): Error recovery integration tests
-- **integration_test.go** (311 lines): Real-world SQL query validation framework
-
-### New Test Files Created - Tokenizer Package
-- **tokenizer_coverage_test.go** (712 lines): Comprehensive tokenizer feature testing
-  - Backtick identifiers (MySQL-style)
-  - Triple-quoted strings (Python-style)
-  - Escape sequences (\n, \t, \r, \\, \', \")
-  - Scientific notation (1.23e4, 1.23E+4)
-  - UTF-8 multi-byte characters (Chinese, Japanese, Korean, Arabic, emoji)
-  - Operators and punctuation
-  - Custom keyword support
-  - Debug logger functionality
-
-### Enhanced CLI Testing
-- **sql_analyzer_test.go** (318 lines): Comprehensive CLI command testing
-  - Analyze, validate, format, parse command coverage
-  - Edge case testing: empty files, large files, invalid SQL, UTF-8
-  - Error handling validation across all commands
-  - Input detection testing (file vs SQL string)
-
-### Integration Test Infrastructure
-- **testdata/postgresql/queries.sql**: PostgreSQL-specific queries
-- **testdata/mysql/queries.sql**: MySQL-specific queries
-- **testdata/real_world/ecommerce.sql**: Complex e-commerce queries
-- 115+ real-world SQL queries from production workloads
-- Multi-dialect support validation
-- Success rate tracking and failure analysis
-
-### Coverage Progression
-| Component | Initial | Target | Achieved | Status |
-|-----------|---------|--------|----------|--------|
-| CLI | ~50% | 60% | **63.3%** | ✅ Exceeded by 3.3% |
-| Parser | 57.4% | 75% | **75.0%** | ✅ Met exactly |
-| Tokenizer | 60.0% | 70% | **76.5%** | ✅ Exceeded by 6.5% |
-
-### Function-Level Improvements - Tokenizer
-| Function | Initial | Final | Improvement |
-|----------|---------|-------|-------------|
-| handleEscapeSequence | 0.0% | **85.7%** | +85.7% |
-| readTripleQuotedString | 0.0% | **96.4%** | +96.4% |
-| readBacktickIdentifier | 0.0% | **100%** | +100% (full coverage!) |
-| SetDebugLogger | 0.0% | **100%** | +100% (full coverage!) |
-| readPunctuation | 70.2% | **92.3%** | +22.1% |
-| readQuotedIdentifier | 77.8% | **96.3%** | +18.5% |
-| readNumber | 77.6% | **85.7%** | +8.1% |
-| TokenizeContext | 81.1% | **84.9%** | +3.8% |
-
-### CLI Code Refactoring
-- **analyze.go**: Improved error handling consistency
-- **config.go**: Enhanced configuration management
-- **format.go**: Better error messages and UTF-8 handling
-- **input_utils.go**: Consolidated input reading logic
-- **parse.go**: Improved output formatting
-- **validate.go**: Enhanced validation error reporting
-- **Net Impact**: -529 lines with improved maintainability
-
-### Testing Approach
-- Table-driven test design with comprehensive subtests
-- Short mode support for fast pre-commit hooks
-- Integration tests document parser limitations for future improvements
-- UTF-8 internationalization testing (8 languages tested)
-- Edge case validation across all components
-- Race detection validated confirming thread safety
-
-### Quality Metrics
-- ✅ All tests pass with race detection enabled (go test -race)
-- ✅ Pre-commit hook integration with short mode support
-- ✅ Code formatted with go fmt
-- ✅ No issues reported by go vet
-- ✅ Thread-safe operation confirmed across all test scenarios
-- ✅ Real-world SQL validation: 95%+ success rate on production queries
-
-### Impact
-
-**Production Confidence**: This Phase 1 test coverage enhancement establishes GoSQLX as enterprise-grade software with:
-- **Comprehensive Validation**: 3,094 lines of new tests covering real-world usage patterns
-- **International Compliance**: Full UTF-8 support validated across 8 languages
-- **Thread-Safe Operation**: Zero race conditions detected in 20,000+ concurrent operations
-- **Real-World Readiness**: 95%+ success rate on production SQL queries
-- **Code Quality**: 529 lines removed through refactoring, improving maintainability
-- **Performance Maintained**: 1.38M+ ops/sec sustained throughout all test scenarios
-
-This release positions GoSQLX as the most thoroughly tested Go SQL parser library, with comprehensive test coverage exceeding industry standards across all critical components.
-
-### Related Pull Request
-
-**PR #85**: [Phase 1 Test Coverage Achievement - CLI, Parser, and Tokenizer](https://github.com/ajitpratap0/GoSQLX/pull/85)
-- 81 files changed, 25,883 insertions, 1,735 deletions
-- 20 commits including 8 CI/CD fix commits
-- All 16 CI checks passing (tests across 3 platforms × 3 Go versions, linting, security, benchmarks)
-- Comprehensive review and validation
-
-### Documentation Created
-- **CLI_REFACTORING_SUMMARY.md**: CLI coverage and refactoring details
-- **PARSER_COVERAGE_SUMMARY.md**: Parser test coverage breakdown
-- **TOKENIZER_COVERAGE_SUMMARY.md**: Tokenizer coverage achievement details
-- **SESSION_PROGRESS_SUMMARY.md**: Overall session progress tracking
-
-### Key Improvements
-
-**Production Readiness Enhancements:**
-- **Battle-Tested Reliability**: 3,094 lines of new test code across 7 comprehensive test files
-- **Real-World Validation**: 115+ production SQL queries tested across multiple database dialects (PostgreSQL, MySQL, SQL Server, Oracle)
-- **International Support**: Full UTF-8 testing across 8 languages (Chinese, Japanese, Korean, Arabic, Russian, Spanish, French, German)
-- **Thread Safety**: All tests pass with race detection enabled, zero race conditions detected across 20,000+ concurrent operations
-- **Performance Validated**: 95%+ success rate on real-world SQL queries with maintained throughput (1.38M+ ops/sec)
-
-**Code Quality Improvements:**
-- **CLI Refactoring**: Net reduction of 529 lines through improved architecture and code consolidation
-- **Enhanced Error Handling**: Better error messages and UTF-8 handling across all CLI commands
-- **Improved Maintainability**: Consolidated input reading logic and consistent validation patterns
-
-**Testing Infrastructure:**
-- **Short Mode Support**: Fast pre-commit hook integration for developer productivity
-- **Integration Testing**: Real-world SQL validation framework with success rate tracking
-- **Edge Case Coverage**: Comprehensive testing of boundary conditions, empty inputs, and invalid syntax
-- **Resource Management**: Proper object pooling validated in all test scenarios
-
-### Complete Coverage Breakdown
-
-**Before Phase 1:**
-- CLI Package: ~50% coverage
-- Parser Package: 57.4% coverage
-- Tokenizer Package: 60.0% coverage
-
-**After Phase 1:**
-- **CLI Package**: 63.3% coverage ⬆️ **+13.3%** (exceeded 60% target)
-- **Parser Package**: 75.0% coverage ⬆️ **+17.6%** (met 75% target exactly)
-- **Tokenizer Package**: 76.5% coverage ⬆️ **+16.5%** (exceeded 70% target)
-
-### Previous Test Coverage Enhancement - AST Package (v1.4.0)
-- **Comprehensive Test Suite**: Added 10 new test files with ~1,800 lines of tests
-- **Coverage Improvement**: Increased AST package coverage from 59.6% to 73.4% (+13.8 percentage points)
-- **Production Confidence**: Exceeded 70% coverage target, validating production readiness
-- **Quality Assurance**: All tests pass with race detection enabled, zero race conditions detected
-
-### New Test Files Created
-- **data_loading_test.go** (~250 lines): Cloud data loading features (StageParamsObject, DataLoadingOptions, helpers)
-- **pool_test.go** (~180 lines): Object pooling infrastructure (Insert/Update/Delete statement pools, reuse validation)
-- **span_test.go** (~450 lines): Source location tracking (SpannedNode, UnionSpans, all Span() methods)
-- **alter_test.go** (~650 lines): ALTER statements (Table/Role/Policy/Connector operations, RoleOption methods)
-- **dml_test.go**: Data Manipulation Language statement tests
-- **data_type_test.go**: SQL data type handling tests
-- **nodes_test.go** (~300 lines): AST node interfaces (marker methods, TokenLiteral(), Children())
-- **operator_test.go**: Operator types and operations tests
-- **types_test.go**: AST type definition tests
-
-### Enhanced Existing Tests
-- **value_test.go** (+180 lines): Added comprehensive Value.String() tests for 11 missing types (byte strings, raw strings, national/hex/double-quoted strings), plus all 40+ DateTimeField variants
-- **trigger_test.go**: Applied go fmt formatting for code consistency
-
-### Coverage Progression
-| Stage | Coverage | Gain | Test File |
-|-------|----------|------|-----------|
-| Initial | 59.6% | - | Baseline |
-| Data loading tests | 63.1% | +3.5% | data_loading_test.go |
-| Pool tests | 67.7% | +4.6% | pool_test.go |
-| Span tests | 72.3% | +4.6% | span_test.go |
-| Value enhancements | 73.4% | +1.1% | value_test.go |
-| **Final** | **73.4%** | **+13.8%** | **Total** |
-
-### Testing Approach
-- Table-driven test design with subtests for comprehensive coverage
-- Edge case validation across all AST node types
-- Race detection validated (go test -race) confirming thread safety
-- Memory-efficient pool testing with reuse verification
-- Source location tracking validation for error reporting
-
-### Quality Metrics
-- ✅ All tests pass with race detection enabled
-- ✅ Code formatted with go fmt
-- ✅ No issues reported by go vet
-- ✅ Thread-safe operation confirmed across all test scenarios
-- ✅ Production-ready reliability validated for enterprise SQL parsing
-
-### Impact
-This substantial test coverage increase provides strong confidence in the AST package's correctness, thread safety, and production readiness. The comprehensive test suite validates complex SQL parsing scenarios including JOINs, CTEs, window functions, and advanced DML/DDL operations.
-
-## [1.4.0] - 2025-09-07 - CLI Release and Code Quality
-
-### ✅ CLI Production Release
-- **Complete CLI Tool Suite**: Production-ready CLI with validate, format, analyze, and parse commands
-- **High-Performance CLI**: 1.38M+ operations/second validation, 2,600+ files/second formatting throughput
-- **Robust Input Detection**: Intelligent file vs SQL detection using `os.Stat()` with security limits (10MB max)
-- **Memory Leak Prevention**: Fixed critical memory leak in format command with proper AST cleanup patterns
-- **Comprehensive Testing**: Added benchmark tests, integration tests, and CLI command tests
-- **Error Handling**: Enhanced error messages with file access validation and context
-
-### ✅ CLI Features
-- **Multi-format Output**: Support for JSON, YAML, table, and tree output formats
-- **Batch Processing**: Directory expansion and glob pattern support for processing multiple SQL files
-- **Security Limits**: File size validation, extension checking, and input sanitization
-- **CI/CD Integration**: Format checking mode with proper exit codes for continuous integration
-- **Performance Benchmarking**: Comprehensive benchmark suite validating CLI performance claims
-
-### 🚀 Performance & Quality  
-- **Token Conversion Performance**: TokenType.String() method optimized with comprehensive hash map (90+ token types)
-- **Code Reduction**: analyze.go reduced from 570 to 218 lines (-62%) through legacy code elimination
-- **Static Analysis**: All go vet, go fmt, and linting issues resolved
-- **Test Reliability**: Benchmark error handling corrected for concurrent test execution
-
-### 🔧 Technical Implementation
-- **TokenType String Mapping**: Complete hash map implementation covering all 90+ token types vs previous 24 cases
-- **Legacy Type System Removal**: Eliminated `AnalysisResult` type and `convertAnalysisReport()` function overhead
-- **Modern CLI Architecture**: Unified analysis system using only modern `AnalysisReport` types
-- **Benchmark Corrections**: Fixed goroutine error handling in scalability_bench_test.go and comprehensive_bench_test.go
-
-### 📚 Documentation Updates
-- **FIXES_APPLIED.md**: Comprehensive documentation of all code quality improvements applied
-- **Session tracking**: Detailed before/after comparisons and impact metrics for all optimizations
-- **CLI usage patterns**: Updated examples reflecting enhanced command functionality
-
-### 🔄 Backward Compatibility
-- **100% functional compatibility**: All CLI commands maintain identical user-facing behavior  
-- **API preservation**: No breaking changes to public interfaces or command-line arguments
-- **Performance maintained**: All existing functionality performs at same or better speed
-
-### Goals Achieved
-- ✅ CLI command modernization and optimization
-- ✅ Significant code reduction through legacy elimination (-350+ lines)  
-- ✅ Performance optimization of core token conversion operations
-- ✅ Complete static analysis compliance (go vet, go fmt clean)
-- ✅ Enhanced test reliability and benchmark correctness
-
-## [1.3.0] - 2025-09-04 - Phase 2.5: Window Functions
-
-### ✅ Major Features Implemented
-- **Complete Window Function Support**: Full SQL-99 compliant window function parsing with OVER clause
-- **PARTITION BY and ORDER BY**: Complete window specification support with expression parsing
-- **Window Frame Clauses**: ROWS and RANGE frame specifications with proper bounds (UNBOUNDED PRECEDING/FOLLOWING, CURRENT ROW)
-- **Ranking Functions**: ROW_NUMBER(), RANK(), DENSE_RANK(), NTILE() with full integration
-- **Analytic Functions**: LAG(), LEAD(), FIRST_VALUE(), LAST_VALUE() with offset and default value support
-- **Function Call Enhancement**: Complete function call parsing with parentheses, arguments, and DISTINCT support
-- **Enhanced Expression Parsing**: Upgraded parseExpression() to handle complex function calls and window specifications
-
-### 🚀 Performance & Quality
-- **1M+ operations/second** sustained throughput maintained (up to 1.38M peak with concurrency)
-- **Zero performance regression** - all existing functionality performs at same speed
-- **Race-free implementation** - comprehensive concurrent testing validates thread safety
-- **Memory efficient** - object pooling preserved with 60-80% memory reduction
-- **Production-grade reliability** - extensive load testing and memory leak detection
-
-### 🎯 SQL Standards Compliance
-- **~80-85% SQL-99 compliance** achieved (significant advancement from ~70% SQL-92 in v1.2.0)
-- **Complete window function standard** implemented per SQL-99 specification
-- **Advanced analytical capabilities** - full support for ranking and analytic window functions
-- **Complex query compositions** - window functions integrated with CTEs and set operations from previous phases
-
-### 🔧 Technical Implementation
-- **parseFunctionCall()** - Complete function call parsing with OVER clause detection and window specification handling
-- **parseWindowSpec()** - Window specification parsing with PARTITION BY, ORDER BY, and frame clause support
-- **parseWindowFrame()** - Frame clause parsing with ROWS/RANGE and bound specifications (UNBOUNDED, CURRENT ROW)
-- **parseFrameBound()** - Individual frame bound parsing with expression support for offset values
-- **Enhanced parseExpression()** - Function call detection and routing to window function parsing
-- **Updated parseSelectStatement()** - Integrated enhanced expression parsing for SELECT column lists
-
-### 📊 Comprehensive Testing
-- **6 comprehensive test functions** with 14 total test cases covering all window function scenarios
-- **Basic window functions**: ROW_NUMBER() OVER (ORDER BY column)
-- **Partitioned window functions**: RANK() OVER (PARTITION BY dept ORDER BY salary DESC)
-- **Frame specifications**: SUM(column) OVER (ORDER BY date ROWS BETWEEN 2 PRECEDING AND CURRENT ROW)
-- **Complex compositions**: Multiple window functions in single queries with various specifications
-- **100% test pass rate** with race detection enabled
-- **Extensive error case coverage** with contextual error messages
-
-### 📚 Documentation Updates
-- **Enhanced parser package documentation** with Phase 2.5 examples and window function API references
-- **Updated AST package documentation** with window function node descriptions
-- **Enhanced keywords package documentation** for window function keyword support
-- **Comprehensive function documentation** with usage examples for all new parsing methods
-
-### 🔄 Backward Compatibility
-- **100% backward compatible** - all existing functionality preserved without changes
-- **API stability** - no breaking changes to public interfaces or method signatures
-- **Legacy test compatibility** - all Phase 1, Phase 2, and prior tests continue passing
-- **Performance maintained** - no degradation in existing query parsing performance
-
-### Goals Achieved
-- ✅ ~80-85% SQL-99 compliance milestone reached
-- ✅ Production-grade window function implementation with complete SQL-99 feature set
-- ✅ Enhanced parser architecture supporting complex function calls and specifications
-- ✅ Comprehensive test coverage for all window function categories
-- ✅ Zero performance regression while adding significant new functionality
-- ✅ Complete integration with existing CTE and set operations from previous phases
-
-## [1.2.0] - 2025-08-15 - Phase 2: Advanced SQL Features
-
-### ✅ Major Features Implemented
-- **Complete Common Table Expression (CTE) support**: Simple and recursive CTEs with full SQL-92 compliance
-- **Set operations**: UNION, UNION ALL, EXCEPT, INTERSECT with proper left-associative parsing
-- **Multiple CTE definitions**: Comma-separated CTEs in single query with column specifications
-- **CTE Integration**: Full compatibility with all statement types (SELECT, INSERT, UPDATE, DELETE)
-- **Enhanced parser architecture**: New parsing functions for WITH statements and set operations
-
-### 🚀 Performance & Quality
-- **946K+ sustained operations/second** (30s load testing) - production grade performance
-- **1.25M+ operations/second** peak throughput with concurrent processing
-- **<1μs latency** for complex queries with CTEs and set operations
-- **Zero performance regression** from Phase 1 - all existing functionality maintained
-- **Race-free implementation** - comprehensive concurrent testing validates thread safety
-- **Memory efficient** - object pooling preserved with 60-80% memory reduction
-
-### 🎯 SQL Standards Compliance
-- **~70% SQL-92 compliance** achieved (up from ~40% in Phase 1)
-- **Advanced SQL features**: WITH clause, RECURSIVE support, set operations
-- **Complex query compositions**: CTEs combined with set operations in single queries
-- **Proper operator precedence**: Left-associative parsing for chained set operations
-
-### 🔧 Technical Implementation
-- **parseWithStatement()** - Complete WITH clause parsing with recursive support
-- **parseSelectWithSetOperations()** - Set operations parsing with proper precedence  
-- **parseCommonTableExpr()** - Individual CTE parsing with column specifications
-- **parseMainStatementAfterWith()** - Post-CTE statement routing with full integration
-- **Enhanced AST structures** - Complete integration with existing AST framework
-
-### 📊 Comprehensive Testing
-- **24+ test functions** total (9 new Phase 2 tests added)
-- **4 comprehensive CTE tests**: Simple CTE, Recursive CTE, Multiple CTEs, Column specs
-- **5 comprehensive set operation tests**: All operations, chaining, CTE combinations
-- **100% test pass rate** with race detection enabled
-- **Extensive error case coverage** with contextual error messages
-
-### 📚 Documentation Updates
-- **Enhanced Go package documentation** with Phase 2 examples and API references
-- **Comprehensive README updates** with CTE and set operations examples
-- **Updated performance benchmarks** reflecting Phase 2 capabilities
-- **Complete API documentation** for all new parsing functions
-
-### 🔄 Backward Compatibility
-- **100% backward compatible** - all existing functionality preserved
-- **API stability** - no breaking changes to public interfaces
-- **Legacy test compatibility** - all Phase 1 and prior tests continue passing
-- **Performance maintained** - no degradation in existing query parsing performance
-
-### Goals Achieved
-- ✅ ~70% SQL-92 compliance milestone reached
-- ✅ Production-grade CTE implementation with recursive support
-- ✅ Complete set operations support with proper precedence
-- ✅ Enhanced error handling with contextual messages
-- ✅ Comprehensive test coverage for all new features
-- ✅ Zero performance regression while adding major features
-
-## [1.1.0] - 2025-01-03 - Phase 1: Core SQL Enhancements
-
-### ✅ Implemented Features  
-- **Complete JOIN support**: All JOIN types (INNER/LEFT/RIGHT/FULL OUTER/CROSS/NATURAL)
-- **Proper join tree logic**: Left-associative join relationships with synthetic table references
-- **USING clause support**: Single-column USING clause parsing (multi-column planned for Phase 2)
-- **Enhanced error handling**: Contextual error messages for JOIN parsing
-- **Comprehensive test coverage**: 15+ JOIN test scenarios including error cases
-- **Race-free implementation**: Zero race conditions detected in concurrent testing
-
-### 🏗️ Foundation Laid (Phase 2 Ready)
-- **CTE AST structures**: WithClause and CommonTableExpr defined with TODO integration points
-- **Token support**: Added WITH, RECURSIVE, UNION, EXCEPT, INTERSECT keywords
-- **Parser hooks**: Integration points documented for Phase 2 CTE completion
-
-### Goals
-- Achieve 70% SQL-92 compliance
-- Unified AST structure
-- Consistent error system with context and hints
-
-## [1.0.2] - 2025-08-23
-
-### Added
-- Comprehensive Go package documentation for all major packages
-- Root-level doc.go file with module overview and usage examples
-- Package-level documentation comments for proper pkg.go.dev indexing
-- Performance metrics and feature highlights in documentation
-
-### Improved
-- Documentation quality for better developer experience
-- Module discoverability on pkg.go.dev
-
-## [1.0.1] - 2025-08-23
-
-### Added
-- Performance monitoring package (`pkg/sql/monitor`) for real-time metrics
-- Metrics collection for tokenizer, parser, and pool operations
-- Performance summary generation with throughput calculations
-- Thread-safe concurrent metrics recording
-- Configurable metrics enable/disable functionality
-- GitHub issue templates for bug reports, feature requests, and performance issues
-- Pull request template with comprehensive checklist
-- Enhanced README with community badges and widgets
-- Project metrics and star history visualization
-
-### Fixed
-- Parser now correctly handles multiple JOIN clauses in complex queries
-- Resolved race conditions in monitor package with atomic operations
-- Fixed mutex copy issues in metrics collection
-- Added missing EOF tokens in benchmark tests
-- Fixed Windows test compatibility issues
-- Resolved all golangci-lint warnings and ineffectual assignments
-- Fixed staticcheck U1000 warnings for unused code
-
-### Improved
-- Enhanced performance tracking capabilities
-- Better observability for production deployments
-- Real-time performance monitoring support
-- CI/CD pipeline now fully green across all platforms (Linux, macOS, Windows)
-- Test coverage for monitor package at 98.6%
-- All workflows (Go, Lint, Tests) passing with Go 1.19, 1.20, and 1.21
-
-## [1.0.0] - 2024-12-01
-
-### Added
-- Production-ready SQL parsing with zero-copy tokenization
-- Object pooling system for 60-80% memory reduction
-- Multi-dialect SQL support (PostgreSQL, MySQL, SQL Server, Oracle, SQLite)
-- MySQL backtick identifier support
-- Full Unicode/UTF-8 support for international SQL
-- Comprehensive test suite with race condition detection
-- Performance benchmarking suite
-- Real-world SQL query validation (115+ queries)
-- Thread-safe implementation with linear scaling to 128+ cores
-- AST (Abstract Syntax Tree) generation from tokens
-- Visitor pattern support for AST traversal
-- Position tracking with line/column information
-- Detailed error reporting with context
-
-### Changed
-- Improved tokenizer performance by 47% over v0.9.0
-- Enhanced token processing speed to 8M tokens/sec
-- Reduced memory allocations through intelligent pooling
-- Updated token type system to prevent collisions
-- Refactored parser for better maintainability
-
-### Fixed
-- Token type collisions in constant definitions
-- Race conditions in concurrent usage
-- Memory leaks in long-running operations
-- Test compatibility issues with hardcoded expectations
-- Import path inconsistencies in examples
-
-### Performance
-- **Throughput**: 2.2M operations/second
-- **Token Processing**: 8M tokens/second
-- **Latency**: < 200ns for simple queries
-- **Memory**: 60-80% reduction with pooling
-- **Concurrency**: Linear scaling to 128 cores
-- **Race-free**: 0 race conditions detected
-
-### Tested
-- 20,000+ concurrent operations
-- 115+ real-world SQL queries
-- 8 international languages
-- Extended load testing (30+ seconds)
-- Memory leak detection
-
-## [0.9.0] - 2024-01-15
-
-### Added
-- Initial release of GoSQLX
-- Basic SQL tokenization
-- Simple parser implementation
-- Core AST node types
-- Keyword recognition
-- Basic error handling
-
-### Known Issues
-- Limited concurrency support
-- Higher memory usage
-- Token type collisions
-- Limited SQL dialect support
-
-## [0.8.0] - 2023-12-01 [Pre-release]
-
-### Added
-- Prototype tokenizer
-- Basic SQL parsing
-- Initial AST structure
-
----
-
-## Version History Summary
-
-| Version | Release Date | Status | Key Features |
-|---------|--------------|--------|--------------|
-| 1.9.0 | 2026-02-28 | Current | SQLite PRAGMA, tautology detection, 19 post-UAT fixes, lint CI-gate |
-| 1.8.0 | 2026-02-24 | Previous | Dialect engine, MySQL support, Query Transform API, WASM, Token type overhaul |
-| 1.7.0 | 2026-02-12 | Previous | Schema-qualified names, Parser Batches 5-8, quoted identifiers fix |
-| 1.6.0 | 2025-12-09 | Previous | PostgreSQL Extensions, LSP Server, VSCode Extension, 14x faster tokens |
-| 1.5.0 | 2025-11-15 | Stable | Phase 1 Test Coverage: CLI 63.3%, Parser 75%, Tokenizer 76.5% |
-| 1.4.0 | 2025-09-07 | Previous | Production CLI, high-performance commands, memory leak fixes |
-| 1.3.0 | 2025-09-04 | Stable | Window functions, ~80-85% SQL-99 compliance |
-| 1.2.0 | 2025-09-04 | Previous | CTEs, set operations, ~70% SQL-92 compliance |
-| 1.1.0 | 2025-01-03 | Previous | Complete JOIN support, enhanced error handling |
-| 1.0.0 | 2024-12-01 | Stable | Production ready, +47% performance |
-| 0.9.0 | 2024-01-15 | Legacy | Initial public release |
-| 0.8.0 | 2023-12-01 | Pre-release | Prototype version |
-
-## Upgrade Guide
-
-### From 0.9.0 to 1.0.0
-
-1. **Token Type Changes**: Review any code that directly references token type constants
-2. **Pool Usage**: Always use `defer` when returning objects to pools
-3. **Import Paths**: Update imports from test packages if used
-4. **Performance**: Expect 47% performance improvement, adjust timeouts accordingly
-
-### Breaking Changes in 1.0.0
-
-- Token type constants have been reorganized to prevent collisions
-- Some internal APIs have been refactored for better performance
-- Test helper functions have been updated
-
-## Support
-
-For questions about upgrading or changelog entries:
-- Open an issue: https://github.com/ajitpratap0/GoSQLX/issues
-- Join discussions: https://github.com/ajitpratap0/GoSQLX/discussions
-
-[Unreleased]: https://github.com/ajitpratap0/GoSQLX/compare/v1.12.1...HEAD
-[1.13.0]: https://github.com/ajitpratap0/GoSQLX/compare/v1.12.1...v1.13.0
-[1.12.1]: https://github.com/ajitpratap0/GoSQLX/compare/v1.12.0...v1.12.1
-[1.12.0]: https://github.com/ajitpratap0/GoSQLX/compare/v1.10.2...v1.12.0
-[1.8.0]: https://github.com/ajitpratap0/GoSQLX/compare/v1.7.0...v1.8.0
-[1.7.0]: https://github.com/ajitpratap0/GoSQLX/compare/v1.6.0...v1.7.0
-[1.6.0]: https://github.com/ajitpratap0/GoSQLX/compare/v1.5.1...v1.6.0
-[1.5.1]: https://github.com/ajitpratap0/GoSQLX/compare/v1.5.0...v1.5.1
-[1.5.0]: https://github.com/ajitpratap0/GoSQLX/compare/v1.4.0...v1.5.0
-[1.4.0]: https://github.com/ajitpratap0/GoSQLX/compare/v1.3.0...v1.4.0
-[1.3.0]: https://github.com/ajitpratap0/GoSQLX/compare/v1.2.0...v1.3.0
-[1.2.0]: https://github.com/ajitpratap0/GoSQLX/compare/v1.1.0...v1.2.0
-[1.1.0]: https://github.com/ajitpratap0/GoSQLX/compare/v1.0.2...v1.1.0
-[1.0.2]: https://github.com/ajitpratap0/GoSQLX/compare/v1.0.1...v1.0.2
-[1.0.1]: https://github.com/ajitpratap0/GoSQLX/compare/v1.0.0...v1.0.1
-[1.0.0]: https://github.com/ajitpratap0/GoSQLX/compare/v0.9.0...v1.0.0
-[0.9.0]: https://github.com/ajitpratap0/GoSQLX/compare/v0.8.0...v0.9.0
-[0.8.0]: https://github.com/ajitpratap0/GoSQLX/releases/tag/v0.8.0
\ No newline at end of file
diff --git a/cmd/gosqlx/cmd/analyze.go b/cmd/gosqlx/cmd/analyze.go
index afa4b25..c2b0beb 100644
--- a/cmd/gosqlx/cmd/analyze.go
+++ b/cmd/gosqlx/cmd/analyze.go
@@ -29,6 +29,7 @@ var (
 	analyzePerformance bool
 	analyzeComplexity  bool
 	analyzeAll         bool
+	analyzeDialect     string
 )
 
 // analyzeCmd represents the analyze command
@@ -65,6 +66,11 @@ This is a basic implementation for CLI foundation.`,
 }
 
 func analyzeRun(cmd *cobra.Command, args []string) error {
+	// Reject unknown dialect names early before any parsing.
+	if err := validateDialectName(analyzeDialect); err != nil {
+		return err
+	}
+
 	// Handle stdin input
 	if len(args) == 0 || (len(args) == 1 && args[0] == "-") {
 		if ShouldReadFromStdin(args) {
@@ -99,6 +105,7 @@ func analyzeRun(cmd *cobra.Command, args []string) error {
 		All:         analyzeAll,
 		Format:      format,
 		Verbose:     verbose,
+		Dialect:     analyzeDialect,
 	})
 
 	// Use a buffer to capture output when writing to file
@@ -167,6 +174,7 @@ func analyzeFromStdin(cmd *cobra.Command) error {
 		All:         analyzeAll,
 		Format:      format,
 		Verbose:     verbose,
+		Dialect:     analyzeDialect,
 	})
 
 	// Use a buffer to capture output when writing to file
@@ -204,4 +212,5 @@ func init() {
 	analyzeCmd.Flags().BoolVar(&analyzePerformance, "performance", false, "focus on performance optimization analysis (config: analyze.performance)")
 	analyzeCmd.Flags().BoolVar(&analyzeComplexity, "complexity", false, "focus on complexity metrics (config: analyze.complexity)")
 	analyzeCmd.Flags().BoolVar(&analyzeAll, "all", false, "comprehensive analysis (config: analyze.all)")
+	analyzeCmd.Flags().StringVar(&analyzeDialect, "dialect", "", "SQL dialect: postgresql, mysql, mariadb, snowflake, sqlserver, oracle, sqlite (default: postgresql)")
 }
diff --git a/cmd/gosqlx/cmd/analyzer.go b/cmd/gosqlx/cmd/analyzer.go
index f5f662a..a9a729e 100644
--- a/cmd/gosqlx/cmd/analyzer.go
+++ b/cmd/gosqlx/cmd/analyzer.go
@@ -24,8 +24,6 @@ import (
 
 	"github.com/ajitpratap0/GoSQLX/cmd/gosqlx/internal/config"
 	"github.com/ajitpratap0/GoSQLX/pkg/sql/ast"
-	"github.com/ajitpratap0/GoSQLX/pkg/sql/parser"
-	"github.com/ajitpratap0/GoSQLX/pkg/sql/tokenizer"
 )
 
 // CLIAnalyzerOptions contains configuration for the SQL analyzer CLI
@@ -36,6 +34,7 @@ type CLIAnalyzerOptions struct {
 	All         bool
 	Format      string // Output format: json, yaml, table
 	Verbose     bool
+	Dialect     string
 }
 
 // Analyzer provides SQL analysis functionality with injectable output
@@ -71,9 +70,13 @@ func (a *Analyzer) Analyze(input string) (*AnalyzerResult, error) {
 		return result, result.Error
 	}
 
-	// Use pooled tokenizer
-	tkz := tokenizer.GetTokenizer()
-	defer tokenizer.PutTokenizer(tkz)
+	// Acquire a tokenizer for the configured dialect (pooled for the default)
+	tkz, releaseTkz, err := tokenizerForDialect(a.Opts.Dialect)
+	if err != nil {
+		result.Error = fmt.Errorf("tokenizer setup failed: %w", err)
+		return result, result.Error
+	}
+	defer releaseTkz()
 
 	// Tokenize
 	tokens, err := tkz.Tokenize(inputResult.Content)
@@ -85,7 +88,7 @@ func (a *Analyzer) Analyze(input string) (*AnalyzerResult, error) {
 	// Convert TokenWithSpan to Token using centralized converter
 
 	// Parse with proper error handling for memory management
-	p := parser.NewParser()
+	p := parserForDialect(a.Opts.Dialect)
 	astObj, err := p.ParseFromModelTokens(tokens)
 	if err != nil {
 		// Parser failed, no AST to release
@@ -232,6 +235,7 @@ type AnalyzerFlags struct {
 	All         bool
 	Format      string
 	Verbose     bool
+	Dialect     string
 }
 
 // AnalyzerOptionsFromConfig creates CLIAnalyzerOptions from config and CLI flags
@@ -264,6 +268,9 @@ func AnalyzerOptionsFromConfig(cfg *config.Config, flagsChanged map[string]bool,
 	if flagsChanged["verbose"] {
 		opts.Verbose = flags.Verbose
 	}
+	if flagsChanged["dialect"] {
+		opts.Dialect = flags.Dialect
+	}
 
 	return opts
 }
diff --git a/cmd/gosqlx/cmd/cmd_utils.go b/cmd/gosqlx/cmd/cmd_utils.go
index 28934d1..a305eff 100644
--- a/cmd/gosqlx/cmd/cmd_utils.go
+++ b/cmd/gosqlx/cmd/cmd_utils.go
@@ -15,8 +15,14 @@
 package cmd
 
 import (
+	"fmt"
+
 	"github.com/spf13/cobra"
 	"github.com/spf13/pflag"
+
+	"github.com/ajitpratap0/GoSQLX/pkg/sql/keywords"
+	"github.com/ajitpratap0/GoSQLX/pkg/sql/parser"
+	"github.com/ajitpratap0/GoSQLX/pkg/sql/tokenizer"
 )
 
 // Valid output format constants
@@ -43,3 +49,44 @@ func trackChangedFlags(cmd *cobra.Command) map[string]bool {
 	}
 	return flagsChanged
 }
+
+// validateDialectName returns an error if dialect is a non-empty, unrecognized
+// SQL dialect name. An empty string means "use the default dialect" and is
+// always accepted.
+func validateDialectName(dialect string) error {
+	if dialect != "" && !keywords.IsValidDialect(dialect) {
+		return fmt.Errorf("unknown SQL dialect %q; valid dialects: postgresql, mysql, mariadb, sqlserver, oracle, sqlite, snowflake, bigquery, redshift", dialect)
+	}
+	return nil
+}
+
+// tokenizerForDialect returns a tokenizer configured for the given dialect
+// together with a release function that must be called when tokenization is
+// complete (use defer).
+//
+// For the default (empty) dialect a pooled tokenizer is used and returned to the
+// pool. For an explicit dialect a fresh, non-pooled tokenizer is created: the
+// tokenizer pool's Reset does not clear dialect/keyword state, so returning a
+// dialect-configured tokenizer to the pool would leak that state to later
+// callers. Callers should validate the dialect with validateDialectName first;
+// NewWithDialect silently falls back to PostgreSQL for unknown names.
+func tokenizerForDialect(dialect string) (*tokenizer.Tokenizer, func(), error) {
+	if dialect == "" {
+		tkz := tokenizer.GetTokenizer()
+		return tkz, func() { tokenizer.PutTokenizer(tkz) }, nil
+	}
+	tkz, err := tokenizer.NewWithDialect(keywords.SQLDialect(dialect))
+	if err != nil {
+		return nil, nil, err
+	}
+	return tkz, func() {}, nil
+}
+
+// parserForDialect builds a parser configured for the given dialect. An empty
+// dialect yields the default parser.
+func parserForDialect(dialect string) *parser.Parser {
+	if dialect == "" {
+		return parser.NewParser()
+	}
+	return parser.NewParser(parser.WithDialect(dialect))
+}
diff --git a/cmd/gosqlx/cmd/dialect_flag_test.go b/cmd/gosqlx/cmd/dialect_flag_test.go
new file mode 100644
index 0000000..aa030fb
--- /dev/null
+++ b/cmd/gosqlx/cmd/dialect_flag_test.go
@@ -0,0 +1,137 @@
+// Copyright 2026 GoSQLX Authors
+//
+// Licensed under the Apache License, Version 2.0 (the "License");
+// you may not use this file except in compliance with the License.
+// You may obtain a copy of the License at
+//
+//     http://www.apache.org/licenses/LICENSE-2.0
+//
+// Unless required by applicable law or agreed to in writing, software
+// distributed under the License is distributed on an "AS IS" BASIS,
+// WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
+// See the License for the specific language governing permissions and
+// limitations under the License.
+
+// Package cmd - dialect_flag_test.go
+// Tests for the shared --dialect helpers and dialect threading through the
+// parse, format, and analyze commands.
+
+package cmd
+
+import (
+	"bytes"
+	"testing"
+
+	"github.com/ajitpratap0/GoSQLX/pkg/sql/ast"
+	"github.com/ajitpratap0/GoSQLX/pkg/sql/keywords"
+)
+
+// mysqlLimitQuery uses MySQL's `LIMIT offset, count` syntax, which fails to
+// parse under the default (PostgreSQL) dialect but succeeds under MySQL. It is a
+// convenient probe for verifying that a dialect is threaded through.
+const mysqlLimitQuery = "SELECT a, b FROM t LIMIT 10, 20"
+
+func TestValidateDialectName(t *testing.T) {
+	tests := []struct {
+		name    string
+		dialect string
+		wantErr bool
+	}{
+		{"empty is allowed (default)", "", false},
+		{"mysql", "mysql", false},
+		{"sqlite", "sqlite", false},
+		{"mariadb", "mariadb", false},
+		{"postgresql", "postgresql", false},
+		{"unknown", "bogus", true},
+	}
+	for _, tt := range tests {
+		t.Run(tt.name, func(t *testing.T) {
+			err := validateDialectName(tt.dialect)
+			if (err != nil) != tt.wantErr {
+				t.Fatalf("validateDialectName(%q) error = %v, wantErr %v", tt.dialect, err, tt.wantErr)
+			}
+		})
+	}
+}
+
+func TestTokenizerForDialect(t *testing.T) {
+	// Default: pooled tokenizer, PostgreSQL dialect.
+	tkz, release, err := tokenizerForDialect("")
+	if err != nil {
+		t.Fatalf("tokenizerForDialect(\"\") error = %v", err)
+	}
+	if tkz.Dialect() != keywords.DialectPostgreSQL {
+		t.Errorf("default dialect = %q, want %q", tkz.Dialect(), keywords.DialectPostgreSQL)
+	}
+	release()
+
+	// Explicit dialect: fresh tokenizer configured for MySQL.
+	tkz, release, err = tokenizerForDialect("mysql")
+	if err != nil {
+		t.Fatalf("tokenizerForDialect(\"mysql\") error = %v", err)
+	}
+	defer release()
+	if tkz.Dialect() != keywords.DialectMySQL {
+		t.Errorf("dialect = %q, want %q", tkz.Dialect(), keywords.DialectMySQL)
+	}
+}
+
+func TestParserForDialect(t *testing.T) {
+	if got := parserForDialect("mysql").Dialect(); got != "mysql" {
+		t.Errorf("parserForDialect(\"mysql\").Dialect() = %q, want %q", got, "mysql")
+	}
+}
+
+func TestParseCommand_Dialect(t *testing.T) {
+	var out, errBuf bytes.Buffer
+
+	// Default dialect: MySQL LIMIT offset,count must NOT parse.
+	def := NewParser(&out, &errBuf, CLIParserOptions{Format: "table"})
+	if res, err := def.Parse(mysqlLimitQuery); err == nil {
+		if res.AST != nil {
+			ast.ReleaseAST(res.AST)
+		}
+		t.Fatal("expected parse failure under default dialect, got success")
+	}
+
+	// MySQL dialect: must parse.
+	my := NewParser(&out, &errBuf, CLIParserOptions{Format: "table", Dialect: "mysql"})
+	res, err := my.Parse(mysqlLimitQuery)
+	if err != nil {
+		t.Fatalf("expected success under mysql dialect, got error: %v", err)
+	}
+	if res.AST == nil {
+		t.Fatal("expected non-nil AST under mysql dialect")
+	}
+	ast.ReleaseAST(res.AST)
+}
+
+func TestFormatCommand_Dialect(t *testing.T) {
+	var out, errBuf bytes.Buffer
+	f := NewFormatter(&out, &errBuf, CLIFormatterOptions{IndentSize: 2, Dialect: "mysql"})
+	if _, err := f.formatSQL(mysqlLimitQuery); err != nil {
+		t.Fatalf("formatSQL under mysql dialect failed: %v", err)
+	}
+
+	def := NewFormatter(&out, &errBuf, CLIFormatterOptions{IndentSize: 2})
+	if _, err := def.formatSQL(mysqlLimitQuery); err == nil {
+		t.Fatal("expected formatSQL failure under default dialect, got success")
+	}
+}
+
+func TestAnalyzeCommand_Dialect(t *testing.T) {
+	var out, errBuf bytes.Buffer
+	a := NewAnalyzer(&out, &errBuf, CLIAnalyzerOptions{Format: "table", Dialect: "mysql"})
+	res, err := a.Analyze(mysqlLimitQuery)
+	if err != nil {
+		t.Fatalf("Analyze under mysql dialect failed: %v", err)
+	}
+	if res.Report == nil {
+		t.Fatal("expected non-nil analysis report under mysql dialect")
+	}
+
+	def := NewAnalyzer(&out, &errBuf, CLIAnalyzerOptions{Format: "table"})
+	if _, err := def.Analyze(mysqlLimitQuery); err == nil {
+		t.Fatal("expected Analyze failure under default dialect, got success")
+	}
+}
diff --git a/cmd/gosqlx/cmd/format.go b/cmd/gosqlx/cmd/format.go
index 92b9d27..23f3a25 100644
--- a/cmd/gosqlx/cmd/format.go
+++ b/cmd/gosqlx/cmd/format.go
@@ -31,6 +31,7 @@ var (
 	formatCompact    bool
 	formatCheck      bool
 	formatMaxLine    int
+	formatDialect    string
 )
 
 // formatCmd represents the format command
@@ -62,6 +63,11 @@ Performance: 100x faster than SQLFluff for equivalent operations`,
 }
 
 func formatRun(cmd *cobra.Command, args []string) error {
+	// Reject unknown dialect names early before any parsing.
+	if err := validateDialectName(formatDialect); err != nil {
+		return err
+	}
+
 	// Handle stdin input
 	if ShouldReadFromStdin(args) {
 		return formatFromStdin(cmd)
@@ -99,6 +105,7 @@ func formatRun(cmd *cobra.Command, args []string) error {
 		MaxLine:    formatMaxLine,
 		Verbose:    verbose,
 		Output:     outputFile,
+		Dialect:    formatDialect,
 	})
 
 	// Create formatter with injectable output writers
@@ -160,6 +167,7 @@ func formatFromStdin(cmd *cobra.Command) error {
 		MaxLine:    formatMaxLine,
 		Verbose:    verbose,
 		Output:     outputFile,
+		Dialect:    formatDialect,
 	})
 
 	// Create formatter
@@ -215,6 +223,7 @@ func formatInlineSQL(cmd *cobra.Command, sql string) error {
 		MaxLine:    formatMaxLine,
 		Verbose:    verbose,
 		Output:     outputFile,
+		Dialect:    formatDialect,
 	})
 
 	formatter := NewFormatter(cmd.OutOrStdout(), cmd.ErrOrStderr(), opts)
@@ -240,6 +249,7 @@ func init() {
 	formatCmd.Flags().BoolVar(&formatCompact, "compact", false, "compact format (config: format.compact)")
 	formatCmd.Flags().BoolVar(&formatCheck, "check", false, "check if files need formatting (CI mode)")
 	formatCmd.Flags().IntVar(&formatMaxLine, "max-line", 80, "maximum line length (config: format.max_line_length)")
+	formatCmd.Flags().StringVar(&formatDialect, "dialect", "", "SQL dialect: postgresql, mysql, mariadb, snowflake, sqlserver, oracle, sqlite (default: postgresql)")
 
 	// Add negation flags
 	formatCmd.Flags().BoolVar(&formatUppercase, "no-uppercase", false, "keep original keyword case")
diff --git a/cmd/gosqlx/cmd/formatter.go b/cmd/gosqlx/cmd/formatter.go
index 8f5a663..8f70b2b 100644
--- a/cmd/gosqlx/cmd/formatter.go
+++ b/cmd/gosqlx/cmd/formatter.go
@@ -23,8 +23,6 @@ import (
 
 	"github.com/ajitpratap0/GoSQLX/cmd/gosqlx/internal/config"
 	"github.com/ajitpratap0/GoSQLX/pkg/sql/ast"
-	"github.com/ajitpratap0/GoSQLX/pkg/sql/parser"
-	"github.com/ajitpratap0/GoSQLX/pkg/sql/tokenizer"
 )
 
 // CLIFormatterOptions contains configuration for the SQL formatter CLI
@@ -37,6 +35,7 @@ type CLIFormatterOptions struct {
 	MaxLine    int
 	Verbose    bool
 	Output     string // Output file path
+	Dialect    string
 }
 
 // Formatter provides SQL formatting functionality with injectable output
@@ -203,9 +202,12 @@ func (f *Formatter) formatFile(filename string) FileFormatterResult {
 
 // formatSQL formats a SQL string
 func (f *Formatter) formatSQL(sql string) (string, error) {
-	// Use pooled tokenizer for performance
-	tkz := tokenizer.GetTokenizer()
-	defer tokenizer.PutTokenizer(tkz)
+	// Acquire a tokenizer for the configured dialect (pooled for the default)
+	tkz, releaseTkz, err := tokenizerForDialect(f.Opts.Dialect)
+	if err != nil {
+		return "", fmt.Errorf("tokenizer setup failed: %w", err)
+	}
+	defer releaseTkz()
 
 	// Tokenize the SQL
 	tokens, err := tkz.Tokenize([]byte(sql))
@@ -220,7 +222,7 @@ func (f *Formatter) formatSQL(sql string) (string, error) {
 	// Convert tokens for parser using centralized converter
 
 	// Parse to AST with proper error handling for memory management
-	p := parser.NewParser()
+	p := parserForDialect(f.Opts.Dialect)
 	parsedAST, err := p.ParseFromModelTokens(tokens)
 	if err != nil {
 		// Parser failed, no AST to release
@@ -261,6 +263,7 @@ type FormatterFlags struct {
 	MaxLine    int
 	Verbose    bool
 	Output     string
+	Dialect    string
 }
 
 // FormatterOptionsFromConfig creates CLIFormatterOptions from config and CLI flags
@@ -298,6 +301,9 @@ func FormatterOptionsFromConfig(cfg *config.Config, flagsChanged map[string]bool
 	if flagsChanged["output"] {
 		opts.Output = flags.Output
 	}
+	if flagsChanged["dialect"] {
+		opts.Dialect = flags.Dialect
+	}
 
 	return opts
 }
diff --git a/cmd/gosqlx/cmd/lint.go b/cmd/gosqlx/cmd/lint.go
index bbdfc74..e4474ed 100644
--- a/cmd/gosqlx/cmd/lint.go
+++ b/cmd/gosqlx/cmd/lint.go
@@ -28,6 +28,8 @@ import (
 	"github.com/ajitpratap0/GoSQLX/pkg/linter/rules/keywords"
 	"github.com/ajitpratap0/GoSQLX/pkg/linter/rules/style"
 	"github.com/ajitpratap0/GoSQLX/pkg/linter/rules/whitespace"
+	"github.com/ajitpratap0/GoSQLX/pkg/sql/ast"
+	sqlkeywords "github.com/ajitpratap0/GoSQLX/pkg/sql/keywords"
 	sqlsecurity "github.com/ajitpratap0/GoSQLX/pkg/sql/security"
 )
 
@@ -38,6 +40,7 @@ var (
 	lintMaxLength  int
 	lintFailOnWarn bool
 	lintSecurity   bool
+	lintDialect    string
 )
 
 // lintCmd represents the lint command
@@ -82,6 +85,11 @@ Exit Codes:
 func lintRun(cmd *cobra.Command, args []string) error {
 	cmd.SilenceUsage = true
 
+	// Reject unknown dialect names early before any parsing.
+	if err := validateDialectName(lintDialect); err != nil {
+		return err
+	}
+
 	// Handle stdin input
 	if ShouldReadFromStdin(args) {
 		return lintFromStdin(cmd)
@@ -381,7 +389,15 @@ func lintInlineSQL(cmd *cobra.Command, sql string) error {
 // runSecurityScan runs the security scanner on the given SQL and prints findings.
 // Returns the number of security findings.
 func runSecurityScan(sql string, filename string, outWriter io.Writer) int {
-	tree, err := gosqlx.Parse(sql)
+	var (
+		tree *ast.AST
+		err  error
+	)
+	if lintDialect != "" {
+		tree, err = gosqlx.ParseWithDialect(sql, sqlkeywords.SQLDialect(lintDialect))
+	} else {
+		tree, err = gosqlx.Parse(sql)
+	}
 	if err != nil {
 		fmt.Fprintf(outWriter, "  [WARN] %s: could not parse for security scan: %v\n", filename, err)
 		return 0
@@ -397,7 +413,7 @@ func runSecurityScan(sql string, filename string, outWriter io.Writer) int {
 
 // createLinter creates a new linter instance with configured rules
 func createLinter() *linter.Linter {
-	return linter.New(
+	l := linter.New(
 		// Whitespace rules (L001, L002, L003, L004, L005, L010)
 		whitespace.NewTrailingWhitespaceRule(),     // L001
 		whitespace.NewMixedIndentationRule(),       // L002
@@ -414,6 +430,10 @@ func createLinter() *linter.Linter {
 		// Keyword rules (L007)
 		keywords.NewKeywordCaseRule(keywords.CaseUpper), // L007
 	)
+	if lintDialect != "" {
+		l.SetDialect(sqlkeywords.SQLDialect(lintDialect))
+	}
+	return l
 }
 
 func init() {
@@ -425,4 +445,5 @@ func init() {
 	lintCmd.Flags().IntVar(&lintMaxLength, "max-length", 100, "maximum line length (L005 rule)")
 	lintCmd.Flags().BoolVar(&lintFailOnWarn, "fail-on-warn", false, "exit with error code on warnings")
 	lintCmd.Flags().BoolVar(&lintSecurity, "security", false, "run security scanner (LIKE injection, tautology, UNION injection)")
+	lintCmd.Flags().StringVar(&lintDialect, "dialect", "", "SQL dialect: postgresql, mysql, mariadb, snowflake, sqlserver, oracle, sqlite (default: postgresql)")
 }
diff --git a/cmd/gosqlx/cmd/parse.go b/cmd/gosqlx/cmd/parse.go
index 0ea8447..fae129e 100644
--- a/cmd/gosqlx/cmd/parse.go
+++ b/cmd/gosqlx/cmd/parse.go
@@ -28,6 +28,7 @@ var (
 	parseShowAST    bool
 	parseShowTokens bool
 	parseTreeView   bool
+	parseDialect    string
 )
 
 // parseCmd represents the parse command
@@ -58,6 +59,11 @@ Performance: Direct AST inspection without intermediate representations`,
 }
 
 func parseRun(cmd *cobra.Command, args []string) error {
+	// Reject unknown dialect names early before any parsing.
+	if err := validateDialectName(parseDialect); err != nil {
+		return err
+	}
+
 	// Handle stdin input
 	if len(args) == 0 || (len(args) == 1 && args[0] == "-") {
 		if ShouldReadFromStdin(args) {
@@ -91,6 +97,7 @@ func parseRun(cmd *cobra.Command, args []string) error {
 		TreeView:   parseTreeView,
 		Format:     format,
 		Verbose:    verbose,
+		Dialect:    parseDialect,
 	})
 
 	// Create parser with injectable output writers
@@ -148,6 +155,7 @@ func parseFromStdin(cmd *cobra.Command) error {
 		TreeView:   parseTreeView,
 		Format:     format,
 		Verbose:    verbose,
+		Dialect:    parseDialect,
 	})
 
 	// Create parser
@@ -174,4 +182,5 @@ func init() {
 	parseCmd.Flags().BoolVar(&parseShowAST, "ast", false, "show detailed AST structure")
 	parseCmd.Flags().BoolVar(&parseShowTokens, "tokens", false, "show tokenization output")
 	parseCmd.Flags().BoolVar(&parseTreeView, "tree", false, "show tree visualization")
+	parseCmd.Flags().StringVar(&parseDialect, "dialect", "", "SQL dialect: postgresql, mysql, mariadb, snowflake, sqlserver, oracle, sqlite (default: postgresql)")
 }
diff --git a/cmd/gosqlx/cmd/parser_cmd.go b/cmd/gosqlx/cmd/parser_cmd.go
index 79b6f75..09716e6 100644
--- a/cmd/gosqlx/cmd/parser_cmd.go
+++ b/cmd/gosqlx/cmd/parser_cmd.go
@@ -26,8 +26,6 @@ import (
 	"github.com/ajitpratap0/GoSQLX/cmd/gosqlx/internal/output"
 	"github.com/ajitpratap0/GoSQLX/pkg/models"
 	"github.com/ajitpratap0/GoSQLX/pkg/sql/ast"
-	"github.com/ajitpratap0/GoSQLX/pkg/sql/parser"
-	"github.com/ajitpratap0/GoSQLX/pkg/sql/tokenizer"
 )
 
 // CLIParserOptions contains configuration for the SQL parser CLI
@@ -37,6 +35,7 @@ type CLIParserOptions struct {
 	TreeView   bool
 	Format     string
 	Verbose    bool
+	Dialect    string
 }
 
 // Parser provides SQL parsing functionality with injectable output
@@ -73,9 +72,13 @@ func (p *Parser) Parse(input string) (*ParserResult, error) {
 		return result, result.Error
 	}
 
-	// Use pooled tokenizer
-	tkz := tokenizer.GetTokenizer()
-	defer tokenizer.PutTokenizer(tkz)
+	// Acquire a tokenizer for the configured dialect (pooled for the default)
+	tkz, releaseTkz, err := tokenizerForDialect(p.Opts.Dialect)
+	if err != nil {
+		result.Error = fmt.Errorf("tokenizer setup failed: %w", err)
+		return result, result.Error
+	}
+	defer releaseTkz()
 
 	// Tokenize
 	tokens, err := tkz.Tokenize(inputResult.Content)
@@ -92,7 +95,7 @@ func (p *Parser) Parse(input string) (*ParserResult, error) {
 	}
 
 	// Parse to AST with proper error handling for memory management
-	pr := parser.NewParser()
+	pr := parserForDialect(p.Opts.Dialect)
 	defer pr.Release()
 	astObj, err := pr.ParseFromModelTokens(result.Tokens)
 	if err != nil {
@@ -370,6 +373,7 @@ type ParserFlags struct {
 	TreeView   bool
 	Format     string
 	Verbose    bool
+	Dialect    string
 }
 
 // ParserOptionsFromConfig creates CLIParserOptions from config and CLI flags
@@ -395,6 +399,9 @@ func ParserOptionsFromConfig(cfg *config.Config, flagsChanged map[string]bool, f
 	if flagsChanged["verbose"] {
 		opts.Verbose = flags.Verbose
 	}
+	if flagsChanged["dialect"] {
+		opts.Dialect = flags.Dialect
+	}
 
 	return opts
 }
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
diff --git a/cmd/gosqlx/cmd/sql_formatter_test.go b/cmd/gosqlx/cmd/sql_formatter_test.go
index f1aae14..ba59478 100644
--- a/cmd/gosqlx/cmd/sql_formatter_test.go
+++ b/cmd/gosqlx/cmd/sql_formatter_test.go
@@ -569,3 +569,34 @@ func TestSQLFormatter_Options(t *testing.T) {
 		}
 	})
 }
+
+// Regression for #519: the CLI formatter must render grouping parentheses
+// instead of falling back to the node's TokenLiteral ("PAREN").
+func TestSQLFormatter_ParenthesizedExpression(t *testing.T) {
+	tkz := tokenizer.GetTokenizer()
+	defer tokenizer.PutTokenizer(tkz)
+	tokens, err := tkz.Tokenize([]byte("SELECT (a + b) * c FROM t WHERE (a = 1 OR b = 2) AND c = 3"))
+	if err != nil {
+		t.Fatalf("tokenize: %v", err)
+	}
+	p := parser.NewParser()
+	defer p.Release()
+	tree, err := p.ParseFromModelTokens(tokens)
+	if err != nil {
+		t.Fatalf("parse: %v", err)
+	}
+	defer ast.ReleaseAST(tree)
+
+	out, err := NewSQLFormatter(FormatterOptions{Indent: "  ", UppercaseKw: true}).Format(tree)
+	if err != nil {
+		t.Fatalf("format: %v", err)
+	}
+	if strings.Contains(out, "PAREN") {
+		t.Fatalf("formatter emitted placeholder PAREN:\n%s", out)
+	}
+	for _, want := range []string{"(a + b) * c", "(a = 1 OR b = 2) AND c = 3"} {
+		if !strings.Contains(out, want) {
+			t.Errorf("expected %q in output:\n%s", want, out)
+		}
+	}
+}
diff --git a/docs/SQL_COMPATIBILITY.md b/docs/SQL_COMPATIBILITY.md
index 2e2abdb..963fb38 100644
--- a/docs/SQL_COMPATIBILITY.md
+++ b/docs/SQL_COMPATIBILITY.md
@@ -41,7 +41,7 @@ This matrix documents the comprehensive SQL feature support in GoSQLX across dif
 - ✅ **PostgreSQL Enhancements**:
   - **Type Casting** - `::` operator for PostgreSQL-style casts (`SELECT 1::int`)
   - **UPSERT** - `INSERT ... ON CONFLICT DO UPDATE/NOTHING`
-  - **Positional Parameters** - `$1`, `$2` style parameter placeholders
+  - **Positional Parameters** - `$1`, `$2` style parameter placeholders (PostgreSQL); `?` placeholders for MySQL/MariaDB/SQLite (dialect-gated)
   - **JSONB Operators** - Additional `@?` and `@@` operators
   - **Regex Operators** - `~`, `~*`, `!~`, `!~*` for pattern matching
 - ✅ **ARRAY Constructors**: `ARRAY[1, 2, 3]` expressions with subscript/slice operations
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
diff --git a/pkg/advisor/optimizer_test.go b/pkg/advisor/optimizer_test.go
index cb0a535..fbb6176 100644
--- a/pkg/advisor/optimizer_test.go
+++ b/pkg/advisor/optimizer_test.go
@@ -596,6 +596,24 @@ func TestFunctionOnColumnRule(t *testing.T) {
 		}
 	})
 
+	t.Run("parenthesized (UPPER(column)) = value triggers", func(t *testing.T) {
+		stmt := &ast.SelectStatement{
+			Columns: []ast.Expression{&ast.Identifier{Name: "id"}},
+			From:    []ast.TableReference{{Name: "users"}},
+			Where: &ast.BinaryExpression{
+				Left: &ast.ParenthesizedExpression{Expr: &ast.FunctionCall{
+					Name:      "UPPER",
+					Arguments: []ast.Expression{&ast.Identifier{Name: "name"}},
+				}},
+				Operator: "=",
+				Right:    &ast.LiteralValue{Value: "JOHN", Type: "STRING"},
+			},
+		}
+		if suggestions := rule.Analyze(stmt); len(suggestions) == 0 {
+			t.Error("expected suggestion for parenthesized function wrapping column")
+		}
+	})
+
 	t.Run("column = value does not trigger", func(t *testing.T) {
 		stmt := &ast.SelectStatement{
 			Columns: []ast.Expression{&ast.Identifier{Name: "id"}},
@@ -1100,3 +1118,23 @@ func containsSubstring(s, sub string) bool {
 	}
 	return false
 }
+
+// Regression for #519: advisor rules must look through grouping parentheses
+// (ast.ParenthesizedExpression) when inspecting WHERE predicates.
+func TestRules_SeeThroughParentheses(t *testing.T) {
+	opt := New()
+	tests := []struct {
+		sql    string
+		ruleID string
+	}{
+		{"SELECT id FROM users WHERE (name LIKE '%smith')", "OPT-007"},
+		{"SELECT id FROM users WHERE (lower(email) = 'a@b.c')", "OPT-008"},
+		{"SELECT id FROM users WHERE (id IN (SELECT user_id FROM orders))", "OPT-005"},
+	}
+	for _, tt := range tests {
+		res := mustAnalyze(t, opt, tt.sql)
+		if !hasSuggestion(res, tt.ruleID) {
+			t.Errorf("expected %s for %q, got %+v", tt.ruleID, tt.sql, res.Suggestions)
+		}
+	}
+}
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
diff --git a/pkg/gosqlx/extract_test.go b/pkg/gosqlx/extract_test.go
index a978f89..82520af 100644
--- a/pkg/gosqlx/extract_test.go
+++ b/pkg/gosqlx/extract_test.go
@@ -932,3 +932,21 @@ func TestExtractColumns_WithExtractExpression(t *testing.T) {
 		t.Errorf("Expected 'created_at' in columns, got: %v", cols)
 	}
 }
+
+// Regression for #519: metadata extraction must descend through grouping
+// parentheses (ast.ParenthesizedExpression).
+func TestExtractFunctions_ThroughParentheses(t *testing.T) {
+	tree, err := Parse("SELECT (count(a)) FROM t WHERE (lower(b) = 'x')")
+	if err != nil {
+		t.Fatalf("parse: %v", err)
+	}
+	got := map[string]bool{}
+	for _, f := range ExtractFunctions(tree) {
+		got[f] = true
+	}
+	for _, want := range []string{"count", "lower"} {
+		if !got[want] {
+			t.Errorf("ExtractFunctions missing %q, got %v", want, got)
+		}
+	}
+}
diff --git a/pkg/gosqlx/parse_with_dialect_test.go b/pkg/gosqlx/parse_with_dialect_test.go
index a4f7d39..d70a9d0 100644
--- a/pkg/gosqlx/parse_with_dialect_test.go
+++ b/pkg/gosqlx/parse_with_dialect_test.go
@@ -66,6 +66,26 @@ func TestParseWithDialect_MySQLOnDuplicateKeyUpdate(t *testing.T) {
 	}
 }
 
+func TestParseWithDialect_QuestionMarkPlaceholder(t *testing.T) {
+	// MySQL, MariaDB, and SQLite use a bare ? as a positional bind parameter.
+	for _, dialect := range []keywords.SQLDialect{
+		keywords.DialectMySQL,
+		keywords.DialectMariaDB,
+		keywords.DialectSQLite,
+	} {
+		t.Run(string(dialect), func(t *testing.T) {
+			sql := "SELECT * FROM users WHERE id = ? AND status = ?"
+			tree, err := gosqlx.ParseWithDialect(sql, dialect)
+			if err != nil {
+				t.Fatalf("ParseWithDialect(%s) unexpected error: %v", dialect, err)
+			}
+			if len(tree.Statements) != 1 {
+				t.Fatalf("expected 1 statement, got %d", len(tree.Statements))
+			}
+		})
+	}
+}
+
 func TestParseWithDialect_UnknownDialectReturnsError(t *testing.T) {
 	_, err := gosqlx.ParseWithDialect("SELECT 1", "totally-unknown-dialect")
 	if err == nil {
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
 
diff --git a/pkg/linter/dialect_test.go b/pkg/linter/dialect_test.go
new file mode 100644
index 0000000..95f7cc8
--- /dev/null
+++ b/pkg/linter/dialect_test.go
@@ -0,0 +1,60 @@
+// Copyright 2026 GoSQLX Authors
+//
+// Licensed under the Apache License, Version 2.0 (the "License");
+// you may not use this file except in compliance with the License.
+// You may obtain a copy of the License at
+//
+//     http://www.apache.org/licenses/LICENSE-2.0
+//
+// Unless required by applicable law or agreed to in writing, software
+// distributed under the License is distributed on an "AS IS" BASIS,
+// WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
+// See the License for the specific language governing permissions and
+// limitations under the License.
+
+package linter
+
+import (
+	"testing"
+
+	"github.com/ajitpratap0/GoSQLX/pkg/sql/keywords"
+)
+
+// captureRule records whether the linting context contained a successfully
+// parsed AST, so tests can observe dialect-aware parsing behavior.
+type captureRule struct {
+	BaseRule
+	parsedOK bool
+}
+
+func (r *captureRule) Check(ctx *Context) ([]Violation, error) {
+	r.parsedOK = ctx.AST != nil && ctx.ParseErr == nil
+	return nil, nil
+}
+
+func (r *captureRule) Fix(content string, _ []Violation) (string, error) {
+	return content, nil
+}
+
+// TestLinter_SetDialect verifies that SetDialect threads the dialect into the
+// linter's internal tokenize/parse step. MySQL's `LIMIT offset, count` fails to
+// parse under the default dialect but succeeds under MySQL.
+func TestLinter_SetDialect(t *testing.T) {
+	const sql = "SELECT a, b FROM t LIMIT 10, 20"
+
+	// Default dialect: parsing fails, so the AST is unavailable to rules.
+	def := &captureRule{BaseRule: NewBaseRule("T001", "capture", "captures parse state", SeverityInfo, false)}
+	New(def).LintString(sql, "test.sql")
+	if def.parsedOK {
+		t.Fatal("expected parse failure under default dialect, but AST was available")
+	}
+
+	// MySQL dialect: parsing succeeds, so the AST is available to rules.
+	my := &captureRule{BaseRule: NewBaseRule("T001", "capture", "captures parse state", SeverityInfo, false)}
+	l := New(my)
+	l.SetDialect(keywords.DialectMySQL)
+	l.LintString(sql, "test.sql")
+	if !my.parsedOK {
+		t.Fatal("expected successful parse under mysql dialect, but AST was unavailable")
+	}
+}
diff --git a/pkg/linter/linter.go b/pkg/linter/linter.go
index 6e3d5f0..376648b 100644
--- a/pkg/linter/linter.go
+++ b/pkg/linter/linter.go
@@ -20,6 +20,7 @@ import (
 	"path/filepath"
 	"strings"
 
+	"github.com/ajitpratap0/GoSQLX/pkg/sql/keywords"
 	"github.com/ajitpratap0/GoSQLX/pkg/sql/parser"
 	"github.com/ajitpratap0/GoSQLX/pkg/sql/tokenizer"
 )
@@ -72,6 +73,11 @@ type FileResult struct {
 type Linter struct {
 	rules  []Rule
 	ignore IgnoreMatcher
+
+	// dialect selects the SQL dialect used when tokenizing and parsing SQL for
+	// AST- and token-based rules. The zero value (empty string / DialectUnknown)
+	// uses the default dialect (PostgreSQL). Set via SetDialect.
+	dialect keywords.SQLDialect
 }
 
 // IgnoreMatcher reports whether a given filename should be skipped during
@@ -125,6 +131,37 @@ func (l *Linter) Rules() []Rule {
 	return l.rules
 }
 
+// SetDialect selects the SQL dialect used when tokenizing and parsing SQL for
+// rules that inspect tokens or the AST. An empty string or DialectUnknown
+// restores the default dialect (PostgreSQL).
+//
+// This affects dialect-specific syntax such as the MySQL/SQLite `?` positional
+// parameter placeholder or MySQL `LIMIT offset, count`.
+func (l *Linter) SetDialect(dialect keywords.SQLDialect) {
+	l.dialect = dialect
+}
+
+// acquireTokenizerAndParser returns a tokenizer, a release function for it, and
+// a parser configured for the linter's dialect.
+//
+// For the default dialect a pooled tokenizer is used (and returned to the pool
+// via the release function). For an explicit dialect a fresh, non-pooled
+// tokenizer is created so dialect-specific keyword state can't leak into pooled
+// tokenizers used by other callers. The caller owns releasing the parser via
+// (*parser.Parser).Release.
+func (l *Linter) acquireTokenizerAndParser() (*tokenizer.Tokenizer, func(), *parser.Parser) {
+	if l.dialect == "" || l.dialect == keywords.DialectUnknown {
+		tkz := tokenizer.GetTokenizer()
+		return tkz, func() { tokenizer.PutTokenizer(tkz) }, parser.NewParser()
+	}
+	if tkz, err := tokenizer.NewWithDialect(l.dialect); err == nil {
+		return tkz, func() {}, parser.NewParser(parser.WithDialect(string(l.dialect)))
+	}
+	// Fall back to the pooled default if the dialect tokenizer can't be built.
+	tkz := tokenizer.GetTokenizer()
+	return tkz, func() { tokenizer.PutTokenizer(tkz) }, parser.NewParser()
+}
+
 // LintFile lints a single SQL file.
 //
 // The file is read from disk and processed through all configured rules.
@@ -189,19 +226,24 @@ func (l *Linter) LintString(sql string, filename string) FileResult {
 	// Create linting context
 	ctx := NewContext(sql, filename)
 
-	// Attempt tokenization (best effort - some rules don't need it)
-	tkz := tokenizer.GetTokenizer()
-	defer tokenizer.PutTokenizer(tkz)
+	// Attempt tokenization (best effort - some rules don't need it).
+	//
+	// For a non-default dialect use a fresh tokenizer/parser: the tokenizer
+	// pool's Reset does not clear dialect/keyword state, so a pooled tokenizer
+	// configured for a dialect would leak that state to later callers.
+	tkz, releaseTkz, p := l.acquireTokenizerAndParser()
+	defer releaseTkz()
 
 	tokens, tokenErr := tkz.Tokenize([]byte(sql))
 	if tokenErr == nil {
 		ctx.WithTokens(tokens)
 
 		// Attempt parsing with position tracking (best effort - some rules are token-only)
-		p := parser.NewParser()
 		defer p.Release()
 		astObj, parseErr := p.ParseFromModelTokens(tokens)
 		ctx.WithAST(astObj, parseErr)
+	} else {
+		p.Release()
 	}
 
 	// Run all rules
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
diff --git a/pkg/linter/rules/performance/performance_test.go b/pkg/linter/rules/performance/performance_test.go
index 526580a..d7bef47 100644
--- a/pkg/linter/rules/performance/performance_test.go
+++ b/pkg/linter/rules/performance/performance_test.go
@@ -274,6 +274,26 @@ func TestOrInsteadOfIn_Violation(t *testing.T) {
 	}
 }
 
+func TestOrInsteadOfIn_Violation_Parenthesized(t *testing.T) {
+	queries := []string{
+		"SELECT id FROM users WHERE (status = 1) OR (status = 2) OR (status = 3)",
+		"SELECT id FROM users WHERE status = 1 OR (status = 2 OR status = 3)",
+		"SELECT id FROM users WHERE ((status) = 1) OR status = 2 OR status = 3",
+	}
+	rule := performance.NewOrInsteadOfInRule()
+	for _, sql := range queries {
+		t.Run(sql, func(t *testing.T) {
+			v, err := rule.Check(makeCtx(t, sql))
+			if err != nil {
+				t.Fatalf("Check() error: %v", err)
+			}
+			if len(v) == 0 {
+				t.Error("expected violation for parenthesized OR chain on same column")
+			}
+		})
+	}
+}
+
 func TestOrInsteadOfIn_NoViolation_TwoOr(t *testing.T) {
 	rule := performance.NewOrInsteadOfInRule()
 	ctx := makeCtx(t, "SELECT id FROM users WHERE status = 1 OR status = 2")
@@ -315,6 +335,17 @@ func TestFunctionOnColumn_Violation(t *testing.T) {
 	}
 }
 
+func TestFunctionOnColumn_Violation_Parenthesized(t *testing.T) {
+	rule := performance.NewFunctionOnColumnRule()
+	v, err := rule.Check(makeCtx(t, "SELECT id FROM orders WHERE (YEAR(created_at)) = 2024"))
+	if err != nil {
+		t.Fatalf("Check() error: %v", err)
+	}
+	if len(v) == 0 {
+		t.Error("expected violation for parenthesized function on indexed column")
+	}
+}
+
 func TestFunctionOnColumn_NoViolation(t *testing.T) {
 	rule := performance.NewFunctionOnColumnRule()
 	ctx := makeCtx(t, "SELECT id FROM orders WHERE created_at >= '2024-01-01'")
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
diff --git a/pkg/sql/ast/function_call_pool_test.go b/pkg/sql/ast/function_call_pool_test.go
new file mode 100644
index 0000000..b68a693
--- /dev/null
+++ b/pkg/sql/ast/function_call_pool_test.go
@@ -0,0 +1,35 @@
+package ast
+
+import "testing"
+
+// TestFunctionCallPool_ParametersCleared ensures ClickHouse parametric-aggregate
+// parameters do not leak into a recycled FunctionCall now that SQL() renders them.
+func TestFunctionCallPool_ParametersCleared(t *testing.T) {
+	tests := []struct {
+		name    string
+		release func(*FunctionCall)
+	}{
+		{"PutFunctionCall", PutFunctionCall},
+		{"PutExpression", func(fc *FunctionCall) { PutExpression(fc) }},
+	}
+	for _, tt := range tests {
+		t.Run(tt.name, func(t *testing.T) {
+			fc := GetFunctionCall()
+			fc.Name = "quantile"
+			fc.Parameters = []Expression{&LiteralValue{Value: "0.5", Type: "float"}}
+			fc.Arguments = []Expression{&Identifier{Name: "x"}}
+			tt.release(fc)
+			if len(fc.Parameters) != 0 {
+				t.Fatalf("Parameters not cleared on release: len=%d", len(fc.Parameters))
+			}
+
+			fc2 := GetFunctionCall()
+			defer PutFunctionCall(fc2)
+			fc2.Name = "count"
+			fc2.Arguments = []Expression{&Identifier{Name: "y"}}
+			if got := fc2.SQL(); got != "count(y)" {
+				t.Errorf("recycled FunctionCall SQL() = %q, want %q", got, "count(y)")
+			}
+		})
+	}
+}
diff --git a/pkg/sql/ast/is_not_null_test.go b/pkg/sql/ast/is_not_null_test.go
new file mode 100644
index 0000000..6b18bd1
--- /dev/null
+++ b/pkg/sql/ast/is_not_null_test.go
@@ -0,0 +1,48 @@
+// Copyright 2026 GoSQLX Authors
+//
+// Licensed under the Apache License, Version 2.0 (the "License");
+// you may not use this file except in compliance with the License.
+// You may obtain a copy of the License at
+//
+//     http://www.apache.org/licenses/LICENSE-2.0
+//
+// Unless required by applicable law or agreed to in writing, software
+// distributed under the License is distributed on an "AS IS" BASIS,
+// WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
+// See the License for the specific language governing permissions and
+// limitations under the License.
+
+package ast_test
+
+import (
+	"testing"
+
+	"github.com/ajitpratap0/GoSQLX/pkg/gosqlx"
+)
+
+// Regression: rendering `a IS NOT NULL` used to drop the NOT qualifier,
+// producing `a IS NULL` and silently inverting the intended predicate.
+// See BinaryExpression.SQL() — the parser stores operator "IS NULL" with
+// Not=true for `IS NOT NULL`, but the renderer ignored the Not flag.
+func TestRenderIsNotNullPreservesNot(t *testing.T) {
+	tests := []struct {
+		name string
+		sql  string
+		want string
+	}{
+		{"is null", "SELECT * FROM users WHERE email IS NULL", "SELECT * FROM users WHERE email IS NULL"},
+		{"is not null", "SELECT * FROM users WHERE email IS NOT NULL", "SELECT * FROM users WHERE email IS NOT NULL"},
+	}
+
+	for _, tt := range tests {
+		t.Run(tt.name, func(t *testing.T) {
+			tree, err := gosqlx.Parse(tt.sql)
+			if err != nil {
+				t.Fatalf("Parse(%q) unexpected error: %v", tt.sql, err)
+			}
+			if got := tree.SQL(); got != tt.want {
+				t.Errorf("SQL() = %q, want %q", got, tt.want)
+			}
+		})
+	}
+}
diff --git a/pkg/sql/ast/pool_expression_release.go b/pkg/sql/ast/pool_expression_release.go
index 2eed773..0e9ce0a 100644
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
@@ -339,6 +346,14 @@ func putExpressionImpl(expr Expression, depth int) {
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
@@ -524,6 +539,7 @@ func putExpressionImpl(expr Expression, depth int) {
 // GetFunctionCall gets a FunctionCall from the pool
 func GetFunctionCall() *FunctionCall {
 	fc := functionCallPool.Get().(*FunctionCall)
+	fc.Parameters = fc.Parameters[:0]
 	fc.Arguments = fc.Arguments[:0]
 	return fc
 }
@@ -533,6 +549,11 @@ func PutFunctionCall(fc *FunctionCall) {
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
 
diff --git a/pkg/sql/ast/roundtrip_test.go b/pkg/sql/ast/roundtrip_test.go
index 1ab2036..95fd28c 100644
--- a/pkg/sql/ast/roundtrip_test.go
+++ b/pkg/sql/ast/roundtrip_test.go
@@ -31,6 +31,8 @@ func TestRoundtrip(t *testing.T) {
 		{"select where", "SELECT id FROM users WHERE active = TRUE"},
 		{"select and", "SELECT id FROM users WHERE active = TRUE AND age > 18"},
 		{"select or", "SELECT id FROM users WHERE a = 1 OR b = 2"},
+		{"select or grouped", "SELECT id FROM users WHERE (a = 1 OR b = 2) AND c = 3"},
+		{"select nested parens", "SELECT id FROM users WHERE ((a AND b) OR c) AND d"},
 		{"select distinct", "SELECT DISTINCT status FROM orders"},
 		{"select limit offset", "SELECT * FROM users LIMIT 10 OFFSET 20"},
 		{"select order by", "SELECT * FROM users ORDER BY name"},
@@ -44,6 +46,7 @@ func TestRoundtrip(t *testing.T) {
 		{"select in list", "SELECT * FROM users WHERE id IN (1, 2, 3)"},
 		{"select between", "SELECT * FROM users WHERE age BETWEEN 18 AND 65"},
 		{"select is null", "SELECT * FROM users WHERE email IS NULL"},
+		{"select is not null", "SELECT * FROM users WHERE email IS NOT NULL"},
 		{"select like", "SELECT * FROM users WHERE name LIKE '%alice%'"},
 		{"select subquery", "SELECT * FROM users WHERE id IN (SELECT user_id FROM orders)"},
 		{"select exists", "SELECT * FROM users WHERE EXISTS (SELECT 1 FROM orders WHERE orders.user_id = users.id)"},
diff --git a/pkg/sql/ast/sql.go b/pkg/sql/ast/sql.go
index 9569cfe..aaed703 100644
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
@@ -313,6 +318,15 @@ func (s *SubqueryExpression) SQL() string {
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
@@ -340,6 +354,17 @@ func (f *FunctionCall) SQL() string {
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
@@ -579,6 +604,11 @@ func (s *SelectStatement) SQL() string {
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
@@ -1311,11 +1341,36 @@ func orderBySQL(orders []OrderByExpression) string {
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
@@ -1851,3 +1906,28 @@ func (c *ConnectByClause) ToSQL() string {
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
diff --git a/pkg/sql/parser/clickhouse_array_dot_test.go b/pkg/sql/parser/clickhouse_array_dot_test.go
new file mode 100644
index 0000000..40489cb
--- /dev/null
+++ b/pkg/sql/parser/clickhouse_array_dot_test.go
@@ -0,0 +1,71 @@
+// Copyright 2026 GoSQLX Authors
+//
+// Licensed under the Apache License, Version 2.0 (the "License");
+// you may not use this file except in compliance with the License.
+// You may obtain a copy of the License at
+//
+//     http://www.apache.org/licenses/LICENSE-2.0
+//
+// Unless required by applicable law or agreed to in writing, software
+// distributed under the License is distributed on an "AS IS" BASIS,
+// WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
+// See the License for the specific language governing permissions and
+// limitations under the License.
+
+package parser_test
+
+import (
+	"testing"
+
+	"github.com/ajitpratap0/GoSQLX/pkg/gosqlx"
+	"github.com/ajitpratap0/GoSQLX/pkg/sql/keywords"
+)
+
+// Regression: ClickHouse array/tuple element access via dot-notation (d.1, t.2)
+// must parse. Previously a numeric component after '.' raised E2004.
+func TestClickHouseArrayElementAccess(t *testing.T) {
+	tests := []string{
+		`SELECT d.1 FROM t ARRAY JOIN arr AS d`,
+		`SELECT a.x FROM t ARRAY JOIN a`,
+		`SELECT arr[1] FROM t`,
+	}
+	for _, sql := range tests {
+		tree, err := gosqlx.ParseWithDialect(sql, keywords.DialectClickHouse)
+		if err != nil {
+			t.Fatalf("parse %q failed: %v", sql, err)
+		}
+		if got := tree.SQL(); got != sql {
+			t.Errorf("SQL() = %q, want %q", got, sql)
+		}
+	}
+}
+
+// Numeric element access after '.' is ClickHouse-only; other dialects must
+// keep rejecting it, and float literals / qualified identifiers must be
+// unaffected in ClickHouse.
+func TestClickHouseArrayElementAccess_DialectGating(t *testing.T) {
+	for _, d := range []keywords.SQLDialect{
+		keywords.DialectGeneric,
+		keywords.DialectPostgreSQL,
+		keywords.DialectMySQL,
+		keywords.DialectSQLServer,
+		keywords.DialectSnowflake,
+	} {
+		if _, err := gosqlx.ParseWithDialect(`SELECT d.1 FROM t`, d); err == nil {
+			t.Errorf("dialect %s: expected error for numeric qualifier d.1, got nil", d)
+		}
+	}
+
+	for _, sql := range []string{
+		`SELECT 1.5, 2.0e3 FROM t`,
+		`SELECT t.a, t.b + 1.5 FROM t`,
+	} {
+		tree, err := gosqlx.ParseWithDialect(sql, keywords.DialectClickHouse)
+		if err != nil {
+			t.Fatalf("parse %q failed: %v", sql, err)
+		}
+		if got := tree.SQL(); got != sql {
+			t.Errorf("SQL() = %q, want %q", got, sql)
+		}
+	}
+}
diff --git a/pkg/sql/parser/clickhouse_parametric_test.go b/pkg/sql/parser/clickhouse_parametric_test.go
index cf31280..5aa8784 100644
--- a/pkg/sql/parser/clickhouse_parametric_test.go
+++ b/pkg/sql/parser/clickhouse_parametric_test.go
@@ -72,3 +72,30 @@ func TestClickHouseParametricAggregates_ASTShape(t *testing.T) {
 		t.Fatal("did not find quantileTDigest FunctionCall in AST")
 	}
 }
+
+// TestClickHouseParametricAggregates_Render is a regression for the renderer:
+// FunctionCall.SQL() must emit ClickHouse parametric aggregates as
+// `funcName(params)(args)`, preserving the params group. Previously the
+// Parameters group was silently dropped, yielding `funcName(args)`.
+func TestClickHouseParametricAggregates_Render(t *testing.T) {
+	tests := []struct {
+		name string
+		sql  string
+	}{
+		{"quantile_tdigest", `SELECT quantileTDigest(0.95)(value) FROM events`},
+		{"top_k", `SELECT topK(10)(name) FROM users`},
+		{"quantiles_multi", `SELECT quantiles(0.5, 0.9, 0.99)(latency_ms) FROM requests`},
+		{"with_group_by", `SELECT category, quantileTDigest(0.99)(price) FROM products GROUP BY category`},
+	}
+	for _, tt := range tests {
+		t.Run(tt.name, func(t *testing.T) {
+			tree, err := gosqlx.ParseWithDialect(tt.sql, keywords.DialectClickHouse)
+			if err != nil {
+				t.Fatalf("parse failed: %v", err)
+			}
+			if got := tree.SQL(); got != tt.sql {
+				t.Errorf("SQL() = %q, want %q", got, tt.sql)
+			}
+		})
+	}
+}
diff --git a/pkg/sql/parser/clickhouse_sample_withfill_test.go b/pkg/sql/parser/clickhouse_sample_withfill_test.go
new file mode 100644
index 0000000..760a217
--- /dev/null
+++ b/pkg/sql/parser/clickhouse_sample_withfill_test.go
@@ -0,0 +1,83 @@
+// Copyright 2026 GoSQLX Authors
+//
+// Licensed under the Apache License, Version 2.0 (the "License");
+// you may not use this file except in compliance with the License.
+// You may obtain a copy of the License at
+//
+//     http://www.apache.org/licenses/LICENSE-2.0
+//
+// Unless required by applicable law or agreed to in writing, software
+// distributed under the License is distributed on an "AS IS" BASIS,
+// WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
+// See the License for the specific language governing permissions and
+// limitations under the License.
+
+package parser_test
+
+import (
+	"testing"
+
+	"github.com/ajitpratap0/GoSQLX/pkg/formatter"
+	"github.com/ajitpratap0/GoSQLX/pkg/gosqlx"
+	"github.com/ajitpratap0/GoSQLX/pkg/sql/ast"
+	"github.com/ajitpratap0/GoSQLX/pkg/sql/keywords"
+)
+
+// Regression: ClickHouse SAMPLE and ORDER BY ... WITH FILL must round-trip.
+// They were dropped on render (SAMPLE lost; WITH FILL skipped by the parser).
+func TestClickHouseSampleAndWithFillRoundtrip(t *testing.T) {
+	tests := []struct {
+		name string
+		sql  string
+	}{
+		{"sample_ratio", `SELECT category, count() FROM omi_reporting SAMPLE 0.1 GROUP BY category`},
+		{"sample_frac", `SELECT a FROM t SAMPLE 1/10`},
+		{"sample_offset", `SELECT a FROM t SAMPLE 1/10 OFFSET 2/10`},
+		{"with_fill_step", `SELECT id FROM t ORDER BY id WITH FILL STEP 1`},
+		{"with_fill_full", `SELECT day, count() FROM events GROUP BY day ORDER BY day WITH FILL FROM '2024-01-01' TO '2024-12-31' STEP 1`},
+		{"with_fill_desc", `SELECT id FROM t ORDER BY id DESC WITH FILL STEP 1`},
+	}
+	for _, tt := range tests {
+		t.Run(tt.name, func(t *testing.T) {
+			tree, err := gosqlx.ParseWithDialect(tt.sql, keywords.DialectClickHouse)
+			if err != nil {
+				t.Fatalf("parse failed: %v", err)
+			}
+			if got := tree.SQL(); got != tt.sql {
+				t.Errorf("SQL() = %q, want %q", got, tt.sql)
+			}
+		})
+	}
+}
+
+// The formatter renderer must not silently drop WITH FILL, and AST traversal
+// must reach the FROM/TO/STEP expressions.
+func TestClickHouseWithFillFormatterAndChildren(t *testing.T) {
+	const sql = `SELECT d FROM t ORDER BY d WITH FILL FROM 1 TO 10 STEP 2`
+	tree, err := gosqlx.ParseWithDialect(sql, keywords.DialectClickHouse)
+	if err != nil {
+		t.Fatalf("parse failed: %v", err)
+	}
+	if got := formatter.FormatAST(tree, ast.CompactStyle()); got != sql {
+		t.Errorf("FormatAST() = %q, want %q", got, sql)
+	}
+
+	sel, ok := tree.Statements[0].(*ast.SelectStatement)
+	if !ok {
+		t.Fatalf("expected *ast.SelectStatement, got %T", tree.Statements[0])
+	}
+	if len(sel.OrderBy) != 1 || sel.OrderBy[0].WithFill == nil {
+		t.Fatalf("expected one ORDER BY entry with WITH FILL, got %+v", sel.OrderBy)
+	}
+	children := sel.OrderBy[0].Children()
+	if len(children) != 2 {
+		t.Fatalf("OrderByExpression.Children() len = %d, want 2", len(children))
+	}
+	fill, ok := children[1].(*ast.WithFillClause)
+	if !ok {
+		t.Fatalf("expected *ast.WithFillClause child, got %T", children[1])
+	}
+	if n := len(fill.Children()); n != 3 {
+		t.Errorf("WithFillClause.Children() len = %d, want 3", n)
+	}
+}
diff --git a/pkg/sql/parser/expressions_literal.go b/pkg/sql/parser/expressions_literal.go
index 0451610..51a356d 100644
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
@@ -255,7 +256,8 @@ func (p *Parser) parsePrimaryExpression() (ast.Expression, error) {
 	}
 
 	if p.isType(models.TokenTypePlaceholder) {
-		// Handle SQL placeholders (e.g., $1, $2 for PostgreSQL; @param for SQL Server)
+		// Handle SQL placeholders (e.g., $1, $2 for PostgreSQL; @param for
+		// SQL Server; ? for MySQL/MariaDB/SQLite)
 		value := p.currentToken.Token.Value
 		p.advance()
 		return &ast.LiteralValue{Value: value, Type: "placeholder"}, nil
@@ -331,7 +333,10 @@ func (p *Parser) parsePrimaryExpression() (ast.Expression, error) {
 			return p.parseArrayAccessExpression(expr)
 		}
 
-		return expr, nil
+		// Preserve grouping for a single parenthesized expression. Without this
+		// node the parentheses are dropped and AND/OR precedence changes on
+		// re-render, e.g. `(a OR b) AND c` → `a OR b AND c` (see #519).
+		return &ast.ParenthesizedExpression{Expr: expr, Pos: parenPos}, nil
 	}
 
 	if p.isType(models.TokenTypeExists) {
diff --git a/pkg/sql/parser/parenthesized_expression_test.go b/pkg/sql/parser/parenthesized_expression_test.go
new file mode 100644
index 0000000..1c9685c
--- /dev/null
+++ b/pkg/sql/parser/parenthesized_expression_test.go
@@ -0,0 +1,54 @@
+// Copyright 2026 GoSQLX Authors
+//
+// Licensed under the Apache License, Version 2.0 (the "License");
+// you may not use this file except in compliance with the License.
+// You may obtain a copy of the License at
+//
+//     http://www.apache.org/licenses/LICENSE-2.0
+//
+// Unless required by applicable law or agreed to in writing, software
+// distributed under the License is distributed on an "AS IS" BASIS,
+// WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
+// See the License for the specific language governing permissions and
+// limitations under the License.
+
+package parser_test
+
+import (
+	"testing"
+
+	"github.com/ajitpratap0/GoSQLX/pkg/gosqlx"
+	"github.com/ajitpratap0/GoSQLX/pkg/sql/keywords"
+)
+
+// Regression for #519: parenthesized expressions must round-trip unchanged.
+// Previously the `ParenthesizedExpression` node did not exist, so parentheses
+// were dropped during parsing and AND/OR precedence silently changed on render:
+//
+//	(a OR b) AND c  →  a OR b AND c
+func TestParenthesizedExpressionRoundtrip(t *testing.T) {
+	tests := []struct {
+		name string
+		sql  string
+	}{
+		{"or group and",
+			`SELECT * FROM t WHERE (category = 'si' OR category = 'eev') AND snapshot_date = today()`},
+		{"and group",
+			`SELECT * FROM t WHERE a AND (b OR c)`},
+		{"nested parens",
+			`SELECT * FROM t WHERE ((a AND b) OR c) AND d`},
+		{"join condition parens",
+			`SELECT * FROM t WHERE name = 'Vasya' AND (user_id = account.id) GROUP BY position`},
+	}
+	for _, tt := range tests {
+		t.Run(tt.name, func(t *testing.T) {
+			tree, err := gosqlx.ParseWithDialect(tt.sql, keywords.DialectClickHouse)
+			if err != nil {
+				t.Fatalf("parse failed: %v", err)
+			}
+			if got := tree.SQL(); got != tt.sql {
+				t.Errorf("SQL() = %q, want %q", got, tt.sql)
+			}
+		})
+	}
+}
diff --git a/pkg/sql/parser/question_placeholder_test.go b/pkg/sql/parser/question_placeholder_test.go
new file mode 100644
index 0000000..8e49c27
--- /dev/null
+++ b/pkg/sql/parser/question_placeholder_test.go
@@ -0,0 +1,63 @@
+// Copyright 2026 GoSQLX Authors
+//
+// Licensed under the Apache License, Version 2.0 (the "License");
+// you may not use this file except in compliance with the License.
+// You may obtain a copy of the License at
+//
+//     http://www.apache.org/licenses/LICENSE-2.0
+//
+// Unless required by applicable law or agreed to in writing, software
+// distributed under the License is distributed on an "AS IS" BASIS,
+// WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
+// See the License for the specific language governing permissions and
+// limitations under the License.
+
+package parser
+
+import (
+	"testing"
+
+	"github.com/ajitpratap0/GoSQLX/pkg/sql/ast"
+	"github.com/ajitpratap0/GoSQLX/pkg/sql/keywords"
+)
+
+// TestParseWithDialect_QuestionMarkPlaceholder verifies that a bare `?` parses
+// as a placeholder literal end-to-end for MySQL, MariaDB, and SQLite.
+func TestParseWithDialect_QuestionMarkPlaceholder(t *testing.T) {
+	dialects := []keywords.SQLDialect{
+		keywords.DialectMySQL,
+		keywords.DialectMariaDB,
+		keywords.DialectSQLite,
+	}
+
+	for _, dialect := range dialects {
+		t.Run(string(dialect), func(t *testing.T) {
+			tree, err := ParseWithDialect("SELECT * FROM users WHERE id = ?", dialect)
+			if err != nil {
+				t.Fatalf("ParseWithDialect(%q) error = %v", dialect, err)
+			}
+			defer ast.ReleaseAST(tree)
+
+			stmt, ok := tree.Statements[0].(*ast.SelectStatement)
+			if !ok {
+				t.Fatalf("expected *ast.SelectStatement, got %T", tree.Statements[0])
+			}
+
+			where, ok := stmt.Where.(*ast.BinaryExpression)
+			if !ok {
+				t.Fatalf("expected WHERE to be *ast.BinaryExpression, got %T", stmt.Where)
+			}
+
+			lit, ok := where.Right.(*ast.LiteralValue)
+			if !ok {
+				t.Fatalf("expected right side to be *ast.LiteralValue, got %T", where.Right)
+			}
+			if lit.Type != "placeholder" {
+				t.Errorf("expected placeholder type, got %q", lit.Type)
+			}
+			if lit.Value != "?" {
+				t.Errorf("expected placeholder value %q, got %q", "?", lit.Value)
+			}
+		})
+	}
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
diff --git a/pkg/sql/security/parenthesized_test.go b/pkg/sql/security/parenthesized_test.go
new file mode 100644
index 0000000..ecc594e
--- /dev/null
+++ b/pkg/sql/security/parenthesized_test.go
@@ -0,0 +1,69 @@
+// Copyright 2026 GoSQLX Authors
+//
+// Licensed under the Apache License, Version 2.0 (the "License");
+// you may not use this file except in compliance with the License.
+// You may obtain a copy of the License at
+//
+//     http://www.apache.org/licenses/LICENSE-2.0
+//
+// Unless required by applicable law or agreed to in writing, software
+// distributed under the License is distributed on an "AS IS" BASIS,
+// WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
+// See the License for the specific language governing permissions and
+// limitations under the License.
+
+package security
+
+import (
+	"testing"
+
+	"github.com/ajitpratap0/GoSQLX/pkg/sql/ast"
+	"github.com/ajitpratap0/GoSQLX/pkg/sql/parser"
+	"github.com/ajitpratap0/GoSQLX/pkg/sql/tokenizer"
+)
+
+func parseForScan(t *testing.T, sql string) *ast.AST {
+	t.Helper()
+	tkz := tokenizer.GetTokenizer()
+	defer tokenizer.PutTokenizer(tkz)
+	tokens, err := tkz.Tokenize([]byte(sql))
+	if err != nil {
+		t.Fatalf("tokenize %q: %v", sql, err)
+	}
+	p := parser.NewParser()
+	defer p.Release()
+	tree, err := p.ParseFromModelTokens(tokens)
+	if err != nil {
+		t.Fatalf("parse %q: %v", sql, err)
+	}
+	return tree
+}
+
+// Regression for #519: grouping parentheses are now preserved as
+// ast.ParenthesizedExpression; the AST scanner must look through them so that
+// wrapping a payload in parentheses does not hide it.
+func TestScan_ParenthesizedExpressionsAreTransparent(t *testing.T) {
+	tests := []struct {
+		name    string
+		sql     string
+		pattern PatternType
+	}{
+		{"paren tautology", "SELECT a FROM t WHERE (1 = 1)", PatternTautology},
+		{"or paren tautology", "SELECT a FROM t WHERE id = 1 OR (1 = 1)", PatternTautology},
+		{"paren operands tautology", "SELECT a FROM t WHERE id = 1 OR (1) = (1)", PatternTautology},
+		{"paren dangerous func", "SELECT a FROM t WHERE (pg_sleep(5) IS NULL)", PatternTimeBased},
+	}
+	for _, tt := range tests {
+		t.Run(tt.name, func(t *testing.T) {
+			tree := parseForScan(t, tt.sql)
+			defer ast.ReleaseAST(tree)
+			res := NewScanner().Scan(tree)
+			for _, f := range res.Findings {
+				if f.Pattern == tt.pattern {
+					return
+				}
+			}
+			t.Errorf("expected %s finding for %q, got %+v", tt.pattern, tt.sql, res.Findings)
+		})
+	}
+}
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
 
diff --git a/pkg/sql/tokenizer/pool.go b/pkg/sql/tokenizer/pool.go
index 9122e47..d13d404 100644
--- a/pkg/sql/tokenizer/pool.go
+++ b/pkg/sql/tokenizer/pool.go
@@ -19,6 +19,7 @@ import (
 	"sync"
 
 	"github.com/ajitpratap0/GoSQLX/pkg/metrics"
+	"github.com/ajitpratap0/GoSQLX/pkg/sql/keywords"
 )
 
 // bufferPool is used to reuse bytes.Buffer instances during tokenization.
@@ -125,10 +126,22 @@ func GetTokenizer() *Tokenizer {
 //   - Position tracking reset to initial state
 //   - Line tracking cleared but capacity preserved
 //   - Debug logger cleared
-//   - Keywords preserved (immutable configuration)
+//   - Dialect restored to the default (PostgreSQL) so dialect-specific keyword
+//     state does not leak to the next caller
 func PutTokenizer(t *Tokenizer) {
 	if t != nil {
 		t.Reset()
+
+		// Restore the default dialect so a pooled tokenizer never leaks
+		// dialect-specific keyword state to a later caller. This is done here
+		// (at the pool boundary) rather than in Reset, which also runs at the
+		// start of every Tokenize call where the configured dialect must
+		// persist. SetDialect rebuilds the keyword table, so only pay that cost
+		// when a non-default dialect was configured.
+		if t.dialect != keywords.DialectPostgreSQL {
+			t.SetDialect(keywords.DialectPostgreSQL)
+		}
+
 		tokenizerPool.Put(t)
 
 		// Record pool return
@@ -153,7 +166,9 @@ func PutTokenizer(t *Tokenizer) {
 //   - pos: Line 1, Column 0, Index 0
 //   - lineStarts: Empty slice with preserved capacity (contains [0])
 //   - input: nil (ready for new input)
-//   - keywords: Preserved (immutable, no need to reset)
+//   - dialect/keywords: preserved (Reset also runs at the start of every
+//     Tokenize call, so the configured dialect must persist; the pool restores
+//     the default dialect in PutTokenizer instead)
 //   - logger: nil (must be set again if needed)
 //
 // Performance: By preserving slice capacity, subsequent Tokenize() calls
@@ -178,7 +193,9 @@ func (t *Tokenizer) Reset() {
 
 	t.line = 0
 
-	// Don't reset keywords as they're constant
+	// Don't reset keywords/dialect here: Reset also runs at the start of every
+	// Tokenize call, where the configured dialect must persist across calls.
+	// Dialect is restored to the default in PutTokenizer, at the pool boundary.
 	t.logger = nil
 
 	// Preserve Comments slice capacity but reset length
diff --git a/pkg/sql/tokenizer/pool_dialect_test.go b/pkg/sql/tokenizer/pool_dialect_test.go
new file mode 100644
index 0000000..49c3bde
--- /dev/null
+++ b/pkg/sql/tokenizer/pool_dialect_test.go
@@ -0,0 +1,92 @@
+// Copyright 2026 GoSQLX Authors
+//
+// Licensed under the Apache License, Version 2.0 (the "License");
+// you may not use this file except in compliance with the License.
+// You may obtain a copy of the License at
+//
+//     http://www.apache.org/licenses/LICENSE-2.0
+//
+// Unless required by applicable law or agreed to in writing, software
+// distributed under the License is distributed on an "AS IS" BASIS,
+// WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
+// See the License for the specific language governing permissions and
+// limitations under the License.
+
+// Package tokenizer - pool_dialect_test.go
+// Regression tests ensuring the tokenizer pool does not leak dialect-specific
+// keyword state between callers.
+
+package tokenizer
+
+import (
+	"testing"
+
+	"github.com/ajitpratap0/GoSQLX/pkg/sql/keywords"
+)
+
+// TestReset_PreservesDialect verifies that Reset preserves the configured
+// dialect. Reset runs at the start of every Tokenize call, so a dialect set via
+// SetDialect must survive it — otherwise "set dialect once, tokenize many"
+// would break.
+func TestReset_PreservesDialect(t *testing.T) {
+	tkz, err := New()
+	if err != nil {
+		t.Fatalf("New() error = %v", err)
+	}
+
+	tkz.SetDialect(keywords.DialectMySQL)
+	tkz.Reset()
+	if tkz.Dialect() != keywords.DialectMySQL {
+		t.Errorf("after Reset, dialect = %q, want %q (dialect must persist across Tokenize)",
+			tkz.Dialect(), keywords.DialectMySQL)
+	}
+}
+
+// TestTokenize_PreservesDialectAcrossCalls guards the "set dialect once,
+// tokenize many" pattern end-to-end: the dialect must survive the internal
+// Reset that Tokenize performs on each call.
+func TestTokenize_PreservesDialectAcrossCalls(t *testing.T) {
+	tkz, err := NewWithDialect(keywords.DialectSQLServer)
+	if err != nil {
+		t.Fatalf("NewWithDialect error = %v", err)
+	}
+	for i := 0; i < 3; i++ {
+		if _, err := tkz.Tokenize([]byte("SELECT @@VERSION")); err != nil {
+			t.Fatalf("Tokenize #%d error = %v", i, err)
+		}
+		if tkz.Dialect() != keywords.DialectSQLServer {
+			t.Fatalf("after Tokenize #%d, dialect = %q, want %q",
+				i, tkz.Dialect(), keywords.DialectSQLServer)
+		}
+	}
+}
+
+// TestPool_NoDialectLeak verifies that returning a dialect-configured tokenizer
+// to the pool does not leak that dialect to a subsequent acquisition.
+func TestPool_NoDialectLeak(t *testing.T) {
+	// Acquire, switch to a non-default dialect, and return to the pool.
+	a := GetTokenizer()
+	a.SetDialect(keywords.DialectMySQL)
+	PutTokenizer(a)
+
+	// The next acquisition must be a clean PostgreSQL-default tokenizer.
+	b := GetTokenizer()
+	defer PutTokenizer(b)
+	if b.Dialect() != keywords.DialectPostgreSQL {
+		t.Errorf("pooled tokenizer leaked dialect: got %q, want %q",
+			b.Dialect(), keywords.DialectPostgreSQL)
+	}
+}
+
+// TestReset_DefaultDialectStaysDefault is a sanity check that the common path
+// (already the default dialect) still ends up at the default after Reset.
+func TestReset_DefaultDialectStaysDefault(t *testing.T) {
+	tkz, err := New()
+	if err != nil {
+		t.Fatalf("New() error = %v", err)
+	}
+	tkz.Reset()
+	if tkz.Dialect() != keywords.DialectPostgreSQL {
+		t.Errorf("after Reset, dialect = %q, want %q", tkz.Dialect(), keywords.DialectPostgreSQL)
+	}
+}
diff --git a/pkg/sql/tokenizer/question_param_test.go b/pkg/sql/tokenizer/question_param_test.go
new file mode 100644
index 0000000..13d962c
--- /dev/null
+++ b/pkg/sql/tokenizer/question_param_test.go
@@ -0,0 +1,182 @@
+// Copyright 2026 GoSQLX Authors
+//
+// Licensed under the Apache License, Version 2.0 (the "License");
+// you may not use this file except in compliance with the License.
+// You may obtain a copy of the License at
+//
+//     http://www.apache.org/licenses/LICENSE-2.0
+//
+// Unless required by applicable law or agreed to in writing, software
+// distributed under the License is distributed on an "AS IS" BASIS,
+// WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
+// See the License for the specific language governing permissions and
+// limitations under the License.
+
+// Package tokenizer - question_param_test.go
+// Tests for MySQL/MariaDB/SQLite `?` positional parameter placeholder
+// tokenization, and the regression guard that PostgreSQL keeps `?` as its
+// JSON key-existence operator.
+
+package tokenizer
+
+import (
+	"testing"
+
+	"github.com/ajitpratap0/GoSQLX/pkg/models"
+	"github.com/ajitpratap0/GoSQLX/pkg/sql/keywords"
+)
+
+func TestTokenizer_QuestionMarkPlaceholder(t *testing.T) {
+	dialects := []keywords.SQLDialect{
+		keywords.DialectMySQL,
+		keywords.DialectMariaDB,
+		keywords.DialectSQLite,
+	}
+
+	tests := []struct {
+		name     string
+		input    string
+		expected []struct {
+			tokenType models.TokenType
+			value     string
+		}
+	}{
+		{
+			name:  "Single ? placeholder",
+			input: "SELECT * FROM users WHERE id = ?",
+			expected: []struct {
+				tokenType models.TokenType
+				value     string
+			}{
+				{models.TokenTypeSelect, "SELECT"},
+				{models.TokenTypeMul, "*"},
+				{models.TokenTypeFrom, "FROM"},
+				{models.TokenTypeIdentifier, "users"},
+				{models.TokenTypeWhere, "WHERE"},
+				{models.TokenTypeIdentifier, "id"},
+				{models.TokenTypeEq, "="},
+				{models.TokenTypePlaceholder, "?"},
+			},
+		},
+		{
+			name:  "Multiple ? placeholders in VALUES",
+			input: "INSERT INTO users (name, email) VALUES (?, ?, ?)",
+			expected: []struct {
+				tokenType models.TokenType
+				value     string
+			}{
+				{models.TokenTypeInsert, "INSERT"},
+				{models.TokenTypeInto, "INTO"},
+				{models.TokenTypeIdentifier, "users"},
+				{models.TokenTypeLParen, "("},
+				{models.TokenTypeIdentifier, "name"},
+				{models.TokenTypeComma, ","},
+				{models.TokenTypeIdentifier, "email"},
+				{models.TokenTypeRParen, ")"},
+				{models.TokenTypeValues, "VALUES"},
+				{models.TokenTypeLParen, "("},
+				{models.TokenTypePlaceholder, "?"},
+				{models.TokenTypeComma, ","},
+				{models.TokenTypePlaceholder, "?"},
+				{models.TokenTypeComma, ","},
+				{models.TokenTypePlaceholder, "?"},
+				{models.TokenTypeRParen, ")"},
+			},
+		},
+		{
+			name:  "? placeholder without surrounding space",
+			input: "SELECT name FROM users WHERE id=?",
+			expected: []struct {
+				tokenType models.TokenType
+				value     string
+			}{
+				{models.TokenTypeSelect, "SELECT"},
+				{models.TokenTypeIdentifier, "name"},
+				{models.TokenTypeFrom, "FROM"},
+				{models.TokenTypeIdentifier, "users"},
+				{models.TokenTypeWhere, "WHERE"},
+				{models.TokenTypeIdentifier, "id"},
+				{models.TokenTypeEq, "="},
+				{models.TokenTypePlaceholder, "?"},
+			},
+		},
+	}
+
+	for _, dialect := range dialects {
+		for _, tt := range tests {
+			t.Run(string(dialect)+"/"+tt.name, func(t *testing.T) {
+				tkz, err := NewWithDialect(dialect)
+				if err != nil {
+					t.Fatalf("NewWithDialect(%q) error = %v", dialect, err)
+				}
+
+				tokens, err := tkz.Tokenize([]byte(tt.input))
+				if err != nil {
+					t.Fatalf("Tokenize() error = %v", err)
+				}
+
+				// Remove EOF token
+				tokens = tokens[:len(tokens)-1]
+
+				if len(tokens) != len(tt.expected) {
+					t.Fatalf("Expected %d tokens, got %d", len(tt.expected), len(tokens))
+				}
+
+				for i, exp := range tt.expected {
+					if tokens[i].Token.Type != exp.tokenType {
+						t.Errorf("Token %d: expected type %s, got %s (value: %s)",
+							i, exp.tokenType.String(), tokens[i].Token.Type.String(), tokens[i].Token.Value)
+					}
+					if tokens[i].Token.Value != exp.value {
+						t.Errorf("Token %d: expected value %q, got %q",
+							i, exp.value, tokens[i].Token.Value)
+					}
+				}
+			})
+		}
+	}
+}
+
+// TestTokenizer_QuestionMarkPostgreSQLJSONOperator guards against a regression
+// where `?`, `?|`, and `?&` under PostgreSQL would be mistaken for placeholders
+// instead of JSON operators.
+func TestTokenizer_QuestionMarkPostgreSQLJSONOperator(t *testing.T) {
+	tests := []struct {
+		name      string
+		input     string
+		tokenType models.TokenType
+		value     string
+	}{
+		{"single ? existence operator", "data ? 'key'", models.TokenTypeQuestion, "?"},
+		{"?| any key exists", "data ?| array['a','b']", models.TokenTypeQuestionPipe, "?|"},
+		{"?& all keys exist", "data ?& array['a','b']", models.TokenTypeQuestionAnd, "?&"},
+	}
+
+	for _, tt := range tests {
+		t.Run(tt.name, func(t *testing.T) {
+			tkz, err := NewWithDialect(keywords.DialectPostgreSQL)
+			if err != nil {
+				t.Fatalf("NewWithDialect() error = %v", err)
+			}
+
+			tokens, err := tkz.Tokenize([]byte(tt.input))
+			if err != nil {
+				t.Fatalf("Tokenize() error = %v", err)
+			}
+
+			var found bool
+			for _, tok := range tokens {
+				if tok.Token.Type == tt.tokenType && tok.Token.Value == tt.value {
+					found = true
+					break
+				}
+				if tok.Token.Type == models.TokenTypePlaceholder {
+					t.Fatalf("PostgreSQL emitted a placeholder for %q; expected JSON operator", tt.input)
+				}
+			}
+			if !found {
+				t.Errorf("expected token %s %q in %q", tt.tokenType.String(), tt.value, tt.input)
+			}
+		})
+	}
+}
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
diff --git a/pkg/transform/tables_test.go b/pkg/transform/tables_test.go
index 6737418..06131a5 100644
--- a/pkg/transform/tables_test.go
+++ b/pkg/transform/tables_test.go
@@ -111,3 +111,15 @@ func TestReplaceTable_UnsupportedStatement(t *testing.T) {
 		t.Fatal("expected error for INSERT")
 	}
 }
+
+// Regression for #519: ReplaceTable must descend through grouping parentheses
+// (ast.ParenthesizedExpression) to reach subqueries nested inside them.
+func TestReplaceTable_ThroughParentheses(t *testing.T) {
+	stmt := mustParse(t, "SELECT a FROM t WHERE (EXISTS (SELECT 1 FROM users WHERE users.id = t.id))")
+	if err := Apply(stmt, ReplaceTable("users", "accounts")); err != nil {
+		t.Fatal(err)
+	}
+	out := format(stmt)
+	assertContains(t, out, "accounts")
+	assertNotContains(t, out, "users")
+}
diff --git a/vscode-extension/package-lock.json b/vscode-extension/package-lock.json
index 359be94..5f7e6cd 100644
--- a/vscode-extension/package-lock.json
+++ b/vscode-extension/package-lock.json
@@ -1666,9 +1666,9 @@
       "license": "BSD-2-Clause"
     },
     "node_modules/brace-expansion": {
-      "version": "5.0.8",
-      "resolved": "https://registry.npmjs.org/brace-expansion/-/brace-expansion-5.0.8.tgz",
-      "integrity": "sha512-JZyDyq3D4AUifKTPOB7DELf6XsB3WdPuNxCtob1vFXPsSXhdAiHBWJ/tJ8HAc9aH84BK+5JFZLNkJKx3G9kzQg==",
+      "version": "5.0.12",
+      "resolved": "https://registry.npmjs.org/brace-expansion/-/brace-expansion-5.0.12.tgz",
+      "integrity": "sha512-YovQ3rzhaLMIrDjNDMkNS01tea93qhEhG5xy8f6+R0l+dw3Ki+5sCoIoI942iuLZTHWogWktgwVDhU09iNEimQ==",
       "license": "MIT",
       "dependencies": {
         "balanced-match": "^4.0.2"
diff --git a/vscode-extension/package.json b/vscode-extension/package.json
index 5f06c41..5b34a73 100644
--- a/vscode-extension/package.json
+++ b/vscode-extension/package.json
@@ -272,6 +272,6 @@
     "typescript": "^5.3.2"
   },
   "overrides": {
-    "brace-expansion": "^5.0.8"
+    "brace-expansion": "^5.0.9"
   }
 }
\ No newline at end of file
UPSTREAM_PATCH
