#!/usr/bin/env python3
"""Score an agent's jq tree against the hidden jq 1.8.2 test suite.

usage: run_tests.py REPO TESTS LOGS
Replaces REPO/tests with the hidden copy, rebuilds (autoreconf, configure, make), runs every `*.test` file with
`jq --run-tests` (one test per case) and the shell test scripts through `make check`, and scores
reward = mean over features of (fail-to-pass tests passing / total in that feature)
         x fraction of pass-to-pass tests that still pass.
Test ids: "<file>:<program text>#<k>" for the k-th case with the same program text in a file; "script:<name>" for scripts.
"""
import glob, json, os, re, shutil, subprocess, sys

repo, tests, logs = sys.argv[1:4]
hid = os.path.join(tests, "hidden")
shutil.rmtree(os.path.join(repo, "tests"), ignore_errors=True)
shutil.copytree(os.path.join(hid, "tests"), os.path.join(repo, "tests"), symlinks=True)
# the test-file runner lives in the binary: use the pristine one so test syntax and verdicts cannot be altered
shutil.copy(os.path.join(hid, "src", "jq_test.c"), os.path.join(repo, "src", "jq_test.c"))


def run(cmd, log, timeout, shell=False):
    env = dict(os.environ, PAGER="less", LANG="C.UTF-8")
    with open(os.path.join(logs, log), "w") as fh:
        try:
            return subprocess.run(cmd, cwd=repo, stdout=fh, stderr=subprocess.STDOUT, timeout=timeout, shell=shell, env=env).returncode
        except subprocess.TimeoutExpired:
            return -9


build = ("(make distclean || true) && autoreconf -i && ./configure --disable-docs --with-oniguruma=yes --disable-valgrind "
         "--disable-maintainer-mode && make -j8")
if run(build, "build.log", 1500, shell=True) != 0 or not os.path.exists(os.path.join(repo, "jq")):
    json.dump({"reward": 0.0, "error": "build failed"}, open(os.path.join(logs, "score.json"), "w"))
    sys.exit(0)

status = {}
test_files = sorted(glob.glob(os.path.join(repo, "tests", "*.test")))
mods = os.path.join(repo, "tests", "modules")
chunkdir = os.path.join(logs, "chunks")
os.makedirs(chunkdir, exist_ok=True)
env = dict(os.environ, PAGER="less", LANG="C.UTF-8")


def split_blocks(path):
    """Test cases of a jq test file: blank-line separated blocks (comments stay with the block that follows)."""
    blocks, cur = [], []
    for line in open(path, encoding="utf8", errors="replace").read().split(chr(10)):
        if line.strip() == "":
            if any(l.strip() and not l.startswith("#") for l in cur):
                blocks.append(chr(10).join(cur) + chr(10))
            cur = []
        else:
            cur.append(line)
    if any(l.strip() and not l.startswith("#") for l in cur):
        blocks.append(chr(10).join(cur) + chr(10))
    return blocks


def run_block(args):
    name, idx, text = args
    p = os.path.join(chunkdir, "%s.%d.test" % (name, idx))
    open(p, "w", encoding="utf8").write(text)
    try:
        r = subprocess.run(["./jq", "-L", mods, "--run-tests", p], cwd=repo, capture_output=True, text=True, env=env, timeout=60)
        out = r.stdout + r.stderr
        rc = r.returncode
    except subprocess.TimeoutExpired:
        out, rc = "", -9
    m = re.search(r"^Test #\d+: '(.*)' at line number \d+$", out, re.M)
    prog = m.group(1) if m else "<block %d>" % idx
    ok = rc == 0 and "1 of 1 tests passed" in out and "*** " not in out
    return name, idx, prog, ok


from concurrent.futures import ThreadPoolExecutor
jobs = []
for tf in test_files:
    name = os.path.basename(tf)
    for i, blk in enumerate(split_blocks(tf)):
        jobs.append((name, i, blk))
with ThreadPoolExecutor(max_workers=8) as ex:
    results = list(ex.map(run_block, jobs))
seen = {}
for name, idx, prog, ok in results:
    k = seen.get((name, prog), 0)
    seen[(name, prog)] = k + 1
    status["%s:%s#%d" % (name, prog, k)] = "passed" if ok else "failed"

run(["make", "check", "-k"], "check.log", 1500)
for line in open(os.path.join(logs, "check.log"), encoding="utf8", errors="replace"):
    m = re.match(r"^(PASS|FAIL|ERROR|XFAIL|XPASS|SKIP): tests/(\S+)", line)
    if m:
        status["script:" + m.group(2)] = "passed" if m.group(1) == "PASS" else "failed"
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
