#!/bin/bash
# Control (must score 0): the full upstream change except 83b3041 feat(cli): add --dialect flag to parse, format, analyze, lint (#526)
# (its non-test Go changes are reverted after applying solution/solve.sh).
set -euo pipefail
cd "${REPO:-/workspace/repo}"
bash "${SOLUTION:-/solution/solve.sh}"
git apply -R --whitespace=nowarn <<'REVERT_PATCH'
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
REVERT_PATCH
