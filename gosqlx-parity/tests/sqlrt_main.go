// Command sqlrt is the round-trip tool our query-review service runs on every SQL file:
// it parses SQL read from standard input and prints what the library makes of it.
//
//	sqlrt [-dialect NAME] [-mode MODE] < query.sql
//
// Modes:
//
//	sql          (default) each parsed statement re-serialized, one per line
//	format       gosqlx.Format with the default options
//	normalize    gosqlx.Normalize
//	fingerprint  gosqlx.Fingerprint
//	transpile    gosqlx.Transpile from -dialect to -to
//	tables       gosqlx.ExtractTables, sorted, one per line
//	functions    gosqlx.ExtractFunctions, sorted, one per line
//
// On a parse error nothing is printed to standard output, the error goes to standard
// error, and the exit code is 1. Unknown flags or dialects exit with code 2.
package main

import (
	"flag"
	"fmt"
	"io"
	"os"
	"sort"

	"github.com/ajitpratap0/GoSQLX/pkg/gosqlx"
	"github.com/ajitpratap0/GoSQLX/pkg/sql/keywords"
	"github.com/ajitpratap0/GoSQLX/pkg/transform"
)

func main() {
	dialect := flag.String("dialect", "postgresql", "SQL dialect")
	to := flag.String("to", "postgresql", "target dialect for -mode transpile")
	mode := flag.String("mode", "sql", "sql, format, normalize, fingerprint, transpile, tables, functions")
	flag.Parse()
	if flag.NArg() != 0 {
		fmt.Fprintln(os.Stderr, "sqlrt reads SQL from standard input only")
		os.Exit(2)
	}
	in, err := io.ReadAll(os.Stdin)
	if err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(2)
	}
	d := keywords.SQLDialect(*dialect)
	if !known(d) || !known(keywords.SQLDialect(*to)) {
		fmt.Fprintln(os.Stderr, "unknown dialect")
		os.Exit(2)
	}
	out, err := run(*mode, string(in), d, keywords.SQLDialect(*to))
	if err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
	fmt.Print(out)
}

func known(d keywords.SQLDialect) bool {
	switch d {
	case "postgresql", "mysql", "mariadb", "sqlserver", "oracle", "sqlite", "snowflake", "clickhouse":
		return true
	}
	return false
}

func run(mode, sql string, d, to keywords.SQLDialect) (string, error) {
	switch mode {
	case "sql":
		tree, err := gosqlx.ParseWithDialect(sql, d)
		if err != nil {
			return "", err
		}
		out := ""
		for _, stmt := range tree.Statements {
			out += transform.FormatSQLWithDialect(stmt, d) + "\n"
		}
		return out, nil
	case "format":
		s, err := gosqlx.Format(sql, gosqlx.DefaultFormatOptions())
		if err != nil {
			return "", err
		}
		return s + "\n", nil
	case "normalize":
		s, err := gosqlx.Normalize(sql)
		if err != nil {
			return "", err
		}
		return s + "\n", nil
	case "fingerprint":
		s, err := gosqlx.Fingerprint(sql)
		if err != nil {
			return "", err
		}
		return s + "\n", nil
	case "transpile":
		s, err := gosqlx.Transpile(sql, d, to)
		if err != nil {
			return "", err
		}
		return s + "\n", nil
	case "tables", "functions":
		tree, err := gosqlx.ParseWithDialect(sql, d)
		if err != nil {
			return "", err
		}
		names := gosqlx.ExtractTables(tree)
		if mode == "functions" {
			names = gosqlx.ExtractFunctions(tree)
		}
		// the library returns these in map order; the service sorts them
		sort.Strings(names)
		out := ""
		for _, n := range names {
			out += n + "\n"
		}
		return out, nil
	}
	fmt.Fprintln(os.Stderr, "unknown mode")
	os.Exit(2)
	return "", nil
}
