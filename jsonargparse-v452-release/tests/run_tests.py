#!/usr/bin/env python3
"""Verifier core for jsonargparse-v452-release.

Copies the agent's repo to a scratch dir, replaces its test directory with the hidden one, runs the suite,
and scores:
  per feature: fraction of the release's new/changed tests (F2P) that pass
  reward = mean(feature fractions) * (fraction of previously passing tests (P2P) that still pass)
  all_pass = every F2P and every P2P test passes
Usage: run_tests.py <repo> <tests_dir> <out_dir>
"""
import collections
import json
import os
import shutil
import subprocess
import sys
import tempfile
import xml.etree.ElementTree as ET

repo, tests, out = sys.argv[1:4]
os.makedirs(out, exist_ok=True)
ids = json.load(open(os.path.join(tests, "ids.json")))
work = tempfile.mkdtemp(prefix="jav.")
dst = os.path.join(work, "repo")
# Only the agent's jsonargparse/ package is taken; the project config (pyproject.toml with the pytest settings) and
# the tests are trusted copies, so files such as a root conftest.py or pytest.ini in the agent's tree are not used.
os.makedirs(dst)
shutil.copytree(os.path.join(repo, "jsonargparse"), os.path.join(dst, "jsonargparse"),
                ignore=shutil.ignore_patterns("__pycache__", "*.pyc", "conftest.py"))
shutil.copy(os.path.join(tests, "base_pyproject.toml"), os.path.join(dst, "pyproject.toml"))
shutil.copytree(os.path.join(tests, "jsonargparse_tests"), os.path.join(dst, "jsonargparse_tests"))

junit = os.path.join(work, "junit.xml")
env = dict(os.environ, PYTHONDONTWRITEBYTECODE="1", TERM="xterm")  # TERM: tput colours in test_shtab
env.pop("PYTHONPATH", None)
p = subprocess.run(
    [sys.executable, "-m", "pytest", "jsonargparse_tests", "-q", "-p", "no:cacheprovider", "--tb=short",
     "--ignore=jsonargparse_tests/test_completions_jsonschema.py", "--continue-on-collection-errors", f"--junitxml={junit}"],
    cwd=dst, env=env, capture_output=True, text=True, timeout=1700)
open(os.path.join(out, "pytest.txt"), "w").write(p.stdout[-60000:] + p.stderr[-4000:])

status = {}
msgs = {}
if os.path.exists(junit):
    for tc in ET.parse(junit).getroot().iter("testcase"):
        tid = tc.get("classname") + "::" + tc.get("name")
        bad = tc.find("failure")
        if bad is None:
            bad = tc.find("error")
        status[tid] = "fail" if bad is not None else ("skip" if tc.find("skipped") is not None else "pass")
        if bad is not None:
            msgs[tid] = (bad.get("message") or "")[:300]

feat_of = ids["features"]
per = collections.defaultdict(lambda: [0, 0])
failed = []
for mod, lst in ids["f2p"].items():
    for tid in lst:
        f = feat_of[mod]
        per[f][1] += 1
        if status.get(tid) == "pass":
            per[f][0] += 1
        else:
            failed.append(tid)
p2p_total = p2p_pass = 0
regress = []
for mod, lst in ids["p2p"].items():
    for tid in lst:
        p2p_total += 1
        if status.get(tid) == "pass":
            p2p_pass += 1
        else:
            regress.append(tid)

fractions = {f: (a / b if b else 0.0) for f, (a, b) in per.items()}
f2p_mean = sum(fractions.values()) / len(fractions) if fractions else 0.0
p2p_frac = p2p_pass / p2p_total if p2p_total else 0.0
reward = round(f2p_mean * p2p_frac, 4)
res = {
    "reward": reward,
    "f2p_passed": sum(a for a, _ in per.values()), "f2p_total": sum(b for _, b in per.values()),
    "p2p_passed": p2p_pass, "p2p_total": p2p_total,
    "all_pass": not failed and not regress,
    "features": {f: {"passed": a, "total": b, "fraction": round(a / b, 4)} for f, (a, b) in sorted(per.items())},
    "failed_f2p_sample": failed[:60],
    "regressions_sample": regress[:30],
    "pytest_returncode": p.returncode,
    "collected": len(status),
}
json.dump(res, open(os.path.join(out, "score.json"), "w"), indent=1)
json.dump({t: msgs.get(t, "") for t in failed[:200]}, open(os.path.join(out, "failure_messages.json"), "w"), indent=1)
print(json.dumps({k: v for k, v in res.items() if k not in ("failed_f2p_sample", "regressions_sample")}, indent=1))
shutil.rmtree(work, ignore_errors=True)
