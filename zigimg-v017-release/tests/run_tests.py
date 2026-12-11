#!/usr/bin/env python3
"""Score an agent's zigimg tree against the hidden zigimg_zig_0.17.0 test suite, built with Zig 0.17.0.

usage: run_tests.py REPO TESTS LOGS
Replaces REPO/tests with the hidden copy and the `test { ... }` block of REPO/zigimg.zig with the hidden one,
builds the test binary (test blocks that do not compile against the agent's API are cut out, see cutcompile.py;
a library that does not compile scores 0), runs it, and scores
reward = mean over features of (fail-to-pass tests passing / total in that feature)
         x fraction of pass-to-pass tests that still pass.
"""
import json, os, re, shutil, subprocess, sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import cutcompile

repo, tests, logs = sys.argv[1:4]
hid = os.path.join(tests, "hidden")
shutil.rmtree(os.path.join(repo, "tests"), ignore_errors=True)
shutil.copytree(os.path.join(hid, "tests"), os.path.join(repo, "tests"))


def test_block(text):
    i = text.rfind(chr(10) + "test {")
    return (i, text[i:]) if i >= 0 else (-1, "")


agent_root = os.path.join(repo, "zigimg.zig")
a = open(agent_root, encoding="utf-8").read()
h = open(os.path.join(hid, "zigimg.zig"), encoding="utf-8").read()
ai, _ = test_block(a)
hi, hblock = test_block(h)
if ai < 0 or hi < 0:
    json.dump({"reward": 0.0, "error": "zigimg.zig has no trailing test block"}, open(os.path.join(logs, "score.json"), "w"))
    sys.exit(0)
open(agent_root, "w", encoding="utf-8", newline="").write(a[:ai] + hblock)

import tempfile
_zc = tempfile.mkdtemp(prefix="zigcache-")
env = dict(os.environ, ZIG_GLOBAL_CACHE_DIR=os.path.join(_zc, "global"), ZIG_LOCAL_CACHE_DIR=os.path.join(_zc, "local"))
shutil.rmtree(os.path.join(repo, "zig-out"), ignore_errors=True)
ok, removed, msg = cutcompile.cut_until_compiles(repo, env)
open(os.path.join(logs, "removed_tests.txt"), "w").write(chr(10).join(removed))
if not ok:
    json.dump({"reward": 0.0, "error": msg}, open(os.path.join(logs, "score.json"), "w"))
    sys.exit(0)

exe = os.path.join(repo, "zig-out", "bin", "zigimgtest")
out = os.path.join(logs, "test.log")
with open(out, "w") as fh:
    try:
        subprocess.run([exe], cwd=repo, stdout=fh, stderr=subprocess.STDOUT, timeout=1500, env=env)
    except subprocess.TimeoutExpired:
        pass

status = {}
pat = re.compile(r"^\d+/\d+ (.*)\.\.\.(OK|SKIP|FAIL.*)$")
seen = {}
for line in open(out, encoding="utf-8", errors="replace"):
    m = pat.match(line.rstrip(chr(10)))
    if m:
        name = m.group(1)
        k = seen.get(name, 0)
        seen[name] = k + 1
        key = name if k == 0 else "%s#%d" % (name, k)
        status[key] = "passed" if m.group(2) == "OK" else "failed"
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
