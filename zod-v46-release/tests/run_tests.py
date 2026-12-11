#!/usr/bin/env python3
"""Score an agent's zod tree against the hidden 4.6.7 test suite.

usage: run_tests.py REPO TESTS LOGS
reward = mean over features of (passed / total tests in that feature's changed test files)
         x fraction of the tests in unchanged test files that still pass.
"""
import json, os, shutil, subprocess, sys

repo, tests, logs = sys.argv[1:4]
src = os.path.join(tests, "z467", "src")
pkg = os.path.join(repo, "packages", "zod")

# replace every test file in the agent's tree with the hidden 4.6.7 copy
for d, _, fs in os.walk(os.path.join(pkg, "src")):
    for f in fs:
        if ".test." in f or os.sep + "tests" in d + os.sep:
            if f.endswith((".ts", ".tsx")) and "tests" in d.split(os.sep) + [f]:
                os.remove(os.path.join(d, f))
for d, _, fs in os.walk(src):
    if "tests" not in os.path.relpath(d, src).split(os.sep) and not any(".test." in f for f in fs):
        continue
    for f in fs:
        s = os.path.join(d, f)
        t = os.path.join(pkg, "src", os.path.relpath(s, src))
        os.makedirs(os.path.dirname(t), exist_ok=True)
        shutil.copy(s, t)

# restore the pristine test runner configuration so the agent cannot alter how tests run
cfg = os.path.join(tests, "config")
for d, _, fs in os.walk(cfg):
    for f in fs:
        s_ = os.path.join(d, f)
        t_ = os.path.join(repo, os.path.relpath(s_, cfg))
        os.makedirs(os.path.dirname(t_), exist_ok=True)
        shutil.copy(s_, t_)

out = os.path.join(logs, "vitest.json")
# run the hash-checked vitest package directly (not a package.json script or a node_modules/.bin shim)
import glob
vt = sorted(glob.glob(os.path.join(repo, "node_modules", ".pnpm", "vitest@*", "node_modules", "vitest", "vitest.mjs")))
vt_cmd = ["node", vt[-1]] if vt else ["pnpm", "exec", "vitest"]
p = subprocess.run(vt_cmd + ["run", "--project", "zod", "--typecheck.enabled=false",
                    "--reporter=json", f"--outputFile={out}"], cwd=repo, capture_output=True, text=True,
                   timeout=1500)
open(os.path.join(logs, "vitest.log"), "w").write(p.stdout[-20000:] + p.stderr[-20000:])
if not os.path.exists(out):
    json.dump({"reward": 0.0, "error": "vitest produced no report"}, open(os.path.join(logs, "score.json"), "w"))
    sys.exit(0)
rep = json.load(open(out))
status = {}
for tf in rep["testResults"]:
    rel = os.path.relpath(tf["name"], pkg).replace(os.sep, "/")
    rel = rel[len("src/v4/"):] if rel.startswith("src/v4/") else rel
    if not tf["assertionResults"]:
        status[rel + "::<file>"] = tf["status"]
    for a in tf["assertionResults"]:
        status[rel + "::" + a["fullName"]] = a["status"]
json.dump(status, open(os.path.join(logs, "status.json"), "w"))
ids_path = os.path.join(tests, "ids.json")
if not os.path.exists(ids_path):
    sys.exit(0)
ids = json.load(open(ids_path))
def frac(keys):
    return sum(status.get(k) == "passed" for k in keys) / len(keys) if keys else 1.0
feature_scores = {k: frac(v) for k, v in ids["features"].items()}
reg = frac(ids["p2p"])
reward = sum(feature_scores.values()) / len(feature_scores) * reg
res = {"reward": round(reward, 4), "features": {k: round(v, 3) for k, v in feature_scores.items()},
       "regression": round(reg, 4)}
json.dump(res, open(os.path.join(logs, "score.json"), "w"), indent=1)
print(json.dumps(res, indent=1))
