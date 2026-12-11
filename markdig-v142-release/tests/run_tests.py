#!/usr/bin/env python3
"""Score an agent's Markdig tree against the hidden 1.4.2 test suite.

usage: run_tests.py REPO TESTS LOGS
Replaces src/Markdig.Tests, src/SpecFileGen and src/Directory.Packages.props with the hidden copies, builds with
the agent's library sources (test code that does not compile against the agent's API is cut out, see
cutcompile.py), runs the net10.0 test run, and scores
reward = mean over features of (fail-to-pass tests passing / total in that feature)
         x fraction of pass-to-pass tests that still pass.
Test ids: "<class>.<test name>" ("#k" suffix for the k-th repeat).
"""
import json, os, re, shutil, subprocess, sys
import xml.etree.ElementTree as ET

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import cutcompile

repo, tests, logs = sys.argv[1:4]
hid = os.path.join(tests, "hidden")
src = os.path.join(repo, "src")
for d in ("Markdig.Tests", "SpecFileGen"):
    shutil.rmtree(os.path.join(src, d), ignore_errors=True)
    shutil.copytree(os.path.join(hid, "src", d), os.path.join(src, d))
shutil.copy(os.path.join(hid, "src", "Directory.Packages.props"), os.path.join(src, "Directory.Packages.props"))
for root, dirs, _ in os.walk(src):
    for d in list(dirs):
        if d in ("bin", "obj"):
            shutil.rmtree(os.path.join(root, d), ignore_errors=True)
            dirs.remove(d)

proj = "src/Markdig.Tests/Markdig.Tests.csproj"
fw = "net10.0"
with open(os.path.join(logs, "restore.log"), "w") as fh:
    rc = subprocess.run(["dotnet", "restore", proj], cwd=repo, stdout=fh, stderr=subprocess.STDOUT, timeout=900).returncode
if rc != 0:
    json.dump({"reward": 0.0, "error": "restore failed"}, open(os.path.join(logs, "score.json"), "w"))
    sys.exit(0)

ok, removed, msg = cutcompile.cut_until_compiles(repo, proj, fw, os.path.join(src, "Markdig.Tests"))
open(os.path.join(logs, "removed_tests.txt"), "w").write(chr(10).join(removed))
if not ok:
    json.dump({"reward": 0.0, "error": msg}, open(os.path.join(logs, "score.json"), "w"))
    sys.exit(0)

trx = os.path.join(logs, "results.trx")
with open(os.path.join(logs, "test.log"), "w") as fh:
    try:
        subprocess.run(["dotnet", "test", proj, "-f", fw, "--no-build", "--logger", "trx;LogFileName=" + trx],
                       cwd=repo, stdout=fh, stderr=subprocess.STDOUT, timeout=1700)
    except subprocess.TimeoutExpired:
        pass

status = {}
if os.path.exists(trx):
    ns = {"t": "http://microsoft.com/schemas/VisualStudio/TeamTest/2010"}
    root = ET.parse(trx).getroot()
    cls = {}
    for ut in root.iter("{%s}UnitTest" % ns["t"]):
        tm = ut.find("t:TestMethod", ns)
        if tm is not None:
            cls[ut.get("id")] = tm.get("className", "")
    seen = {}
    for r in root.iter("{%s}UnitTestResult" % ns["t"]):
        name = cls.get(r.get("testId"), "") + "." + r.get("testName", "")
        k = seen.get(name, 0)
        seen[name] = k + 1
        key = name if k == 0 else "%s#%d" % (name, k)
        status[key] = "passed" if r.get("outcome") == "Passed" else "failed"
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
