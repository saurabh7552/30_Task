#!/usr/bin/env python3
"""Score an agent's ocamlformat tree against the hidden 0.29.0 formatting test suite.

usage: run_tests.py REPO TESTS LOGS
Replaces REPO/test with the hidden copy, builds with dune and runs `dune test test/passing`. Every expected-output
file test/passing/refs.*/<name>.ref is one test case: it passes only if the formatter rule for it succeeded, its
output (_build/default/test/passing/refs.*/<name>.stdout) is byte-identical to the .ref, and dune reports no difference for it. Expected
stderr files (`.err`) count only when the expected file exists in the tree (dune 3.x reports a spurious difference
for a missing, i.e. empty, expectation).
reward = mean over features of (fail-to-pass cases passing / total in that feature)
         x fraction of pass-to-pass cases that still pass.
"""
import json, os, re, shutil, subprocess, sys

repo, tests, logs = sys.argv[1:4]
hid = os.path.join(tests, "hidden")
shutil.rmtree(os.path.join(repo, "test"), ignore_errors=True)
shutil.copytree(os.path.join(hid, "test"), os.path.join(repo, "test"))
shutil.rmtree(os.path.join(repo, "_build"), ignore_errors=True)

env = dict(os.environ)
opam_bin = "/home/opam/.opam/5.3/bin"
env["PATH"] = opam_bin + ":" + env.get("PATH", "")
env["OPAMROOT"] = "/home/opam/.opam"


def run(cmd, log, timeout):
    with open(os.path.join(logs, log), "w") as fh:
        try:
            return subprocess.run(cmd, cwd=repo, stdout=fh, stderr=subprocess.STDOUT, timeout=timeout, env=env).returncode
        except subprocess.TimeoutExpired:
            return -9


if run(["dune", "build", "@install", "-j8"], "build.log", 2400) != 0:
    json.dump({"reward": 0.0, "error": "build failed"}, open(os.path.join(logs, "score.json"), "w"))
    sys.exit(0)

test_rc = run(["dune", "test", "test/passing", "-j8"], "test.log", 2400)
failed = set()
pat = re.compile(r'^File "(test/passing/[^"]+)", line')
for line in open(os.path.join(logs, "test.log"), encoding="utf-8", errors="replace"):
    m = pat.match(line)
    if m:
        f = m.group(1)
        if f.endswith(".err") and not os.path.exists(os.path.join(repo, f)):
            continue
        failed.add(f)

status = {}
base = os.path.join(repo, "test", "passing")
out_base = os.path.join(repo, "_build", "default", "test", "passing")
tested_refs = set(re.findall(r"\(diff (\S+\.ref) ", open(os.path.join(base, "gen", "dune.inc"), encoding="utf-8").read()))


def read(path):
    with open(path, "rb") as fh:
        return fh.read()


def produced_ok(d, f):
    # positive evidence: the formatter rule for this case ran successfully (dune removes the targets of a failed
    # action) and its output is byte-identical to the expected file; same for stderr when a .err file is expected
    name = f[:-len(".ref")]
    out = os.path.join(out_base, d, name + ".stdout")
    if not os.path.isfile(out) or read(out) != read(os.path.join(base, d, f)):
        return False
    err = os.path.join(base, d, name + ".err")
    if os.path.exists(err):
        got = os.path.join(out_base, d, name + ".stderr")
        if not os.path.isfile(got) or read(got) != read(err):
            return False
    return True


for d in sorted(os.listdir(base)):
    if not d.startswith("refs."):
        continue
    for f in sorted(os.listdir(os.path.join(base, d))):
        # a .ref file with no rule in gen/dune.inc (e.g. option.ml.ref, which has no input) is never checked: not a case
        if f.endswith(".ref") and f in tested_refs:
            rel = "test/passing/%s/%s" % (d, f)
            status[rel] = "passed" if (rel not in failed and test_rc != -9 and produced_ok(d, f)) else "failed"
json.dump(status, open(os.path.join(logs, "status.json"), "w"))

ids_path = os.path.join(tests, "ids.json")
if not os.path.exists(ids_path):
    print("cases:", len(status), "passed:", sum(v == "passed" for v in status.values()))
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
