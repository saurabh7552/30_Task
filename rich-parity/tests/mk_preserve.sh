#!/bin/bash
# Authoring tool: tests/preserve.txt = the repo's own tests (tests/repo_tests = the checkout's tests) that pass both on the
# checkout's rich and on the reference build, i.e. behaviour the change set leaves alone.
# Run inside the task image:  docker run --rm -v <task>:/task -v <refpkg dir containing rich/>:/ref IMG bash /task/tests/mk_preserve.sh
set -u
W=$(mktemp -d)
run() { # dir label
  (cd "$1" && PYTHONPATH="$1" python -m pytest -q -p no:cacheprovider --junitxml "$W/$2.xml" tests >"$W/$2.log" 2>&1; tail -2 "$W/$2.log")
}
cp -r /workspace/repo "$W/base" && rm -rf "$W/base/tests" && cp -r /task/tests/repo_tests "$W/base/tests"
cp -r /workspace/repo "$W/ref" && rm -rf "$W/ref/rich" "$W/ref/tests" && cp -r /ref/rich "$W/ref/rich" && cp -r /task/tests/repo_tests "$W/ref/tests"
run "$W/base" base
run "$W/ref" ref
python - "$W" <<'PY'
import sys, xml.etree.ElementTree as ET
w = sys.argv[1]
def passed(n):
    s = set()
    for tc in ET.parse("%s/%s.xml" % (w, n)).getroot().iter("testcase"):
        if not any(ch.tag in ("failure", "error", "skipped") for ch in tc):
            s.add(tc.get("classname", "") + "::" + tc.get("name", ""))
    return s
a, b = passed("base"), passed("ref")
print("base passes", len(a), "ref passes", len(b), "both", len(a & b))
print("only base:", sorted(a - b)[:60])
print("only ref:", sorted(b - a)[:10])
open("/task/tests/preserve.txt", "w").write("".join(x + "\n" for x in sorted(a & b)))
PY
