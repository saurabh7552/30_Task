// Command score reads `go test -json` output from stdin and prints a JSON summary with
// per-feature pass fractions. Feature = the word after "Test" up to the first "_" of a top-level test.
package main

import (
	"bufio"
	"encoding/json"
	"fmt"
	"os"
	"path/filepath"
	"regexp"
	"sort"
	"strings"
)

// required lists the top-level tests declared in the harness sources (dir = os.Args[1]). Every one of them
// is scored: a test with no final pass/fail/skip record (crash, hang, timeout, build failure) is a failure.
func required(dir string) []string {
	re := regexp.MustCompile(`(?m)^func (Test[A-Za-z0-9_]+)\(\s*\w+\s+\*testing\.T\s*\)`)
	files, _ := filepath.Glob(filepath.Join(dir, "*_test.go"))
	var names []string
	for _, f := range files {
		b, err := os.ReadFile(f)
		if err != nil {
			continue
		}
		for _, m := range re.FindAllStringSubmatch(string(b), -1) {
			names = append(names, m[1])
		}
	}
	return names
}

type event struct {
	Action string
	Test   string
}

func main() {
	status := map[string]string{} // top-level test -> pass|fail|skip
	sc := bufio.NewScanner(os.Stdin)
	sc.Buffer(make([]byte, 1<<20), 1<<24)
	for sc.Scan() {
		var e event
		if json.Unmarshal(sc.Bytes(), &e) != nil || e.Test == "" || strings.Contains(e.Test, "/") {
			continue
		}
		switch e.Action {
		case "pass", "fail", "skip":
			status[e.Test] = e.Action
		}
	}
	// Tests that never finished (crash, timeout) count as failures.
	if len(os.Args) > 1 {
		for _, name := range required(os.Args[1]) {
			if _, ok := status[name]; !ok {
				status[name] = "missing"
			}
		}
	}
	type feat struct{ pass, total int }
	feats := map[string]*feat{}
	var failed []string
	for name, st := range status {
		f := strings.TrimPrefix(name, "Test")
		if i := strings.Index(f, "_"); i > 0 {
			f = f[:i]
		}
		if feats[f] == nil {
			feats[f] = &feat{}
		}
		feats[f].total++
		if st == "pass" {
			feats[f].pass++
		} else {
			failed = append(failed, name)
		}
	}
	sort.Strings(failed)
	names := make([]string, 0, len(feats))
	for n := range feats {
		names = append(names, n)
	}
	sort.Strings(names)
	var sum float64
	out := map[string]any{}
	per := map[string]any{}
	totalPass, total := 0, 0
	for _, n := range names {
		f := feats[n]
		frac := float64(f.pass) / float64(f.total)
		per[n] = map[string]any{"passed": f.pass, "total": f.total, "fraction": round(frac)}
		sum += frac
		totalPass += f.pass
		total += f.total
	}
	score := 0.0
	if len(names) > 0 {
		score = sum / float64(len(names))
	}
	out["score"] = round(score) // mean of per-feature pass fractions
	out["tests_passed"] = totalPass
	out["tests_total"] = total
	out["all_pass"] = total > 0 && totalPass == total
	out["features"] = per
	if len(failed) > 40 {
		failed = failed[:40]
	}
	out["failed_tests"] = failed
	b, _ := json.MarshalIndent(out, "", " ")
	fmt.Println(string(b))
}

func round(f float64) float64 { return float64(int(f*10000+0.5)) / 10000 }
