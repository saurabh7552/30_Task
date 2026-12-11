#!/usr/bin/env python3
"""Score an agent's dplyr tree against the hidden dplyr 1.2.1 test suite.

usage: run_tests.py REPO TESTS LOGS
Replaces REPO/tests with the hidden copy, loads the package from source (pkgload) and runs the testthat suite with
the JUnit reporter. One test is one `test_that()` block, identified as "<file>::<description>"; it passes when it
has no failure or error. A package that does not compile or load scores 0.
reward = mean over features of (fail-to-pass tests passing / total in that feature)
         x fraction of pass-to-pass tests that still pass.
"""
import json, os, shutil, subprocess, sys
import xml.etree.ElementTree as ET

repo, tests, logs = sys.argv[1:4]
hid = os.path.join(tests, "hidden")
shutil.rmtree(os.path.join(repo, "tests"), ignore_errors=True)
shutil.copytree(os.path.join(hid, "tests"), os.path.join(repo, "tests"))
for junk in ("src/dplyr.so", "src/symbols.rds"):
    p = os.path.join(repo, junk)
    if os.path.exists(p):
        os.remove(p)
for root, _, files in os.walk(os.path.join(repo, "src")):
    for f in files:
        if f.endswith((".o", ".so", ".dll")):
            os.remove(os.path.join(root, f))

xml_path = os.path.join(logs, "junit.xml")
script = (
    'options(warn=1); '
    'res <- tryCatch(pkgload::load_all(".", quiet=TRUE), error=function(e) {cat("LOADFAIL", conditionMessage(e), "\\n"); quit(status=3)}); '
    'testthat::test_dir("tests/testthat", package="dplyr", load_package="none", stop_on_failure=FALSE, '
    'reporter=testthat::JunitReporter$new(file="%s"))' % xml_path.replace("\\", "/")
)
log = os.path.join(logs, "test.log")
with open(log, "w") as fh:
    try:
        rc = subprocess.run(["Rscript", "--no-init-file", "-e", script], cwd=repo, stdout=fh, stderr=subprocess.STDOUT, timeout=2700).returncode
    except subprocess.TimeoutExpired:
        rc = -9
if rc == 3 or not os.path.exists(xml_path):
    json.dump({"reward": 0.0, "error": "package did not load or tests did not run"}, open(os.path.join(logs, "score.json"), "w"))
    sys.exit(0)

status = {}
root = ET.parse(xml_path).getroot()
for tc in root.iter("testcase"):
    name = "%s::%s" % (tc.get("classname", ""), tc.get("name", ""))
    k = name
    n = 1
    while k in status:
        k = "%s#%d" % (name, n)
        n += 1
    bad = tc.find("failure") is not None or tc.find("error") is not None
    skipped = tc.find("skipped") is not None
    status[k] = "failed" if bad else ("skipped" if skipped else "passed")
json.dump(status, open(os.path.join(logs, "status.json"), "w"))

ids_path = os.path.join(tests, "ids.json")
if not os.path.exists(ids_path):
    print("tests seen:", len(status), "passed:", sum(v == "passed" for v in status.values()))
    sys.exit(0)
ids = json.load(open(ids_path))


def frac(keys):
    return sum(status.get(k) == "passed" for k in keys) / len(keys) if keys else 1.0


feature_scores = {k: frac(v) for k, v in ids["features"].items()}
reg = frac(ids["p2p"])
reward = sum(feature_scores.values()) / len(feature_scores) * reg
res = {"reward": round(reward, 4), "features": {k: round(v, 3) for k, v in feature_scores.items()}, "regression": round(reg, 4)}
json.dump(res, open(os.path.join(logs, "score.json"), "w"), indent=1)
print(json.dumps(res, indent=1))
