#!/usr/bin/env python3
"""Score an agent's ormolu tree against the hidden 0.9.0.0 formatting examples.

usage: run_tests.py REPO TESTS LOGS
Replaces REPO/tests and REPO/data with the hidden copies (only the example runner is kept: tests/Spec.hs,
tests/Ormolu/PrinterSpec.hs, tests/Ormolu/TestConfig.hs) and the `test-suite tests` stanza of REPO/ormolu.cabal with
the hidden one, builds with cabal against the cached Hackage packages and runs the hspec suite. One test is one
example "<path>.hs works"; it passes when the formatted output equals the expected `-out` file and formatting
the output again changes nothing. A library that does not build scores 0.
reward = mean over features of (fail-to-pass examples passing / total in that feature)
         x fraction of pass-to-pass examples that still pass.
"""
import json, os, re, shutil, subprocess, sys

repo, tests, logs = sys.argv[1:4]
hid = os.path.join(tests, "hidden")
for d in ("tests", "data"):
    shutil.rmtree(os.path.join(repo, d), ignore_errors=True)
shutil.copytree(os.path.join(hid, "tests"), os.path.join(repo, "tests"))
shutil.copytree(os.path.join(hid, "data"), os.path.join(repo, "data"))

cabal_path = os.path.join(repo, "ormolu.cabal")
agent = open(cabal_path, encoding="utf-8").read()
hidden = open(os.path.join(hid, "ormolu.cabal"), encoding="utf-8").read()
ai = agent.find(chr(10) + "test-suite tests")
hi = hidden.find(chr(10) + "test-suite tests")
if ai < 0 or hi < 0:
    json.dump({"reward": 0.0, "error": "ormolu.cabal has no test-suite tests stanza"}, open(os.path.join(logs, "score.json"), "w"))
    sys.exit(0)
open(cabal_path, "w", encoding="utf-8", newline="").write(agent[:ai] + hidden[hi:])

open(os.path.join(repo, "cabal.project.verify"), "w").write(
    "packages: ." + chr(10) + "index-state: 2026-02-17T00:12:25Z" + chr(10) + "tests: True" + chr(10) +
    "allow-newer:" + chr(10) + "    *:template-haskell," + chr(10) + "    *:base," + chr(10))
shutil.rmtree(os.path.join(repo, "dist-newstyle"), ignore_errors=True)


def run(cmd, log, timeout):
    with open(os.path.join(logs, log), "w") as fh:
        try:
            return subprocess.run(cmd, cwd=repo, stdout=fh, stderr=subprocess.STDOUT, timeout=timeout).returncode
        except subprocess.TimeoutExpired:
            return -9


common = ["--offline", "--project-file=cabal.project.verify"]
if run(["cabal", "build"] + common + ["--enable-tests", "all"], "build.log", 3000) != 0:
    json.dump({"reward": 0.0, "error": "build failed"}, open(os.path.join(logs, "score.json"), "w"))
    sys.exit(0)
run(["cabal", "test"] + common + ["--test-show-details=direct", "ormolu:test:tests"], "test.log", 1800)

status = {}
leaf = re.compile(r"^(\s+)(.*?) \[(✔|✘)\]\s*$")
for line in open(os.path.join(logs, "test.log"), encoding="utf-8", errors="replace"):
    m = leaf.match(line.rstrip(chr(10)))
    if m:
        name = m.group(2)
        k = name
        n = 1
        while k in status:
            k = "%s#%d" % (name, n)
            n += 1
        status[k] = "passed" if m.group(3) == "✔" else "failed"
json.dump(status, open(os.path.join(logs, "status.json"), "w"), ensure_ascii=False)

ids_path = os.path.join(tests, "ids.json")
if not os.path.exists(ids_path):
    print("tests seen:", len(status), "passed:", sum(v == "passed" for v in status.values()))
    sys.exit(0)
ids = json.load(open(ids_path, encoding="utf-8"))


def frac(keys):
    return sum(status.get(k) == "passed" for k in keys) / len(keys) if keys else 1.0


feature_scores = {k: frac(v) for k, v in ids["features"].items()}
reg = frac(ids["p2p"])
reward = sum(feature_scores.values()) / len(feature_scores) * reg
res = {"reward": round(reward, 4), "features": {k: round(v, 3) for k, v in feature_scores.items()}, "regression": round(reg, 4)}
json.dump(res, open(os.path.join(logs, "score.json"), "w"), indent=1)
print(json.dumps(res, indent=1))
