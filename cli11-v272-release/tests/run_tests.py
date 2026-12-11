#!/usr/bin/env python3
"""Score an agent's CLI11 tree against the hidden v2.7.2 test suite.

usage: run_tests.py REPO TESTS LOGS
Replaces REPO/tests with the hidden copy, configures and builds the test executables with CMake/Ninja against the
agent's include/ and src/ (test cases that do not compile against the agent's API are cut out, see cutcompile.py),
runs every test executable with Catch2's JUnit reporter, and scores
reward = mean over features of (fail-to-pass cases passing / total in that feature)
         x fraction of pass-to-pass cases that still pass.
Test ids: "<suite>:<classname>.<name>" ("#k" suffix for repeats).
"""
import glob, json, os, shutil, subprocess, sys
import xml.etree.ElementTree as ET

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import cutcompile

repo, tests, logs = sys.argv[1:4]
hid = os.path.join(tests, "hidden")
shutil.rmtree(os.path.join(repo, "tests"), ignore_errors=True)
shutil.copytree(os.path.join(hid, "tests"), os.path.join(repo, "tests"), symlinks=True)
build = os.path.join(repo, "build")
shutil.rmtree(build, ignore_errors=True)

cfg = ["cmake", "-S", ".", "-B", "build", "-G", "Ninja", "-DCMAKE_BUILD_TYPE=Debug", "-DCLI11_BUILD_TESTS=ON",
       "-DCLI11_BUILD_EXAMPLES=OFF", "-DCLI11_BUILD_DOCS=OFF"]
with open(os.path.join(logs, "configure.log"), "w") as fh:
    rc = subprocess.run(cfg, cwd=repo, stdout=fh, stderr=subprocess.STDOUT, timeout=900).returncode
if rc != 0:
    json.dump({"reward": 0.0, "error": "configure failed"}, open(os.path.join(logs, "score.json"), "w"))
    sys.exit(0)

ok, removed, msg = cutcompile.cut_until_compiles(repo, "build", os.path.join(repo, "tests"))
open(os.path.join(logs, "removed_tests.txt"), "w").write(chr(10).join(removed))
if not ok:
    json.dump({"reward": 0.0, "error": msg}, open(os.path.join(logs, "score.json"), "w"))
    sys.exit(0)

status = {}
tdir = os.path.join(build, "tests")
for exe in sorted(glob.glob(os.path.join(tdir, "*Test"))):
    name = os.path.basename(exe)
    xml = os.path.join(logs, name + ".xml")
    try:
        subprocess.run([exe, "-r", "junit", "-o", xml], cwd=tdir, capture_output=True, timeout=600)
    except subprocess.TimeoutExpired:
        pass
    if not os.path.exists(xml):
        continue
    try:
        root = ET.parse(xml).getroot()
    except ET.ParseError:
        continue
    seen = {}
    for tc in root.iter("testcase"):
        key = "%s:%s.%s" % (name, tc.get("classname", ""), tc.get("name", ""))
        k = seen.get(key, 0)
        seen[key] = k + 1
        if k:
            key = "%s#%d" % (key, k)
        bad = tc.find("failure") is not None or tc.find("error") is not None or tc.get("status") == "fail"
        status[key] = "failed" if bad else "passed"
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
