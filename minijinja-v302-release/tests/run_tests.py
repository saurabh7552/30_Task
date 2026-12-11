#!/usr/bin/env python3
"""Score an agent's minijinja tree against the hidden 3.0.2 integration test suite.

usage: run_tests.py REPO TESTS LOGS
Reduces the workspace to the minijinja crate, replaces minijinja/tests with the hidden copy, builds the test
binaries offline with all features (test functions that do not compile against the agent's API are cut out, see
cutcompile.py), runs them with insta in "force pass, write .snap.new" mode and scores
reward = mean over features of (fail-to-pass cases passing / total in that feature)
         x fraction of pass-to-pass cases that still pass.
A case is a libtest function ("<binary>::<name>") or one snapshot file ("snap::<file>"): a snapshot fails when
the run wrote a .snap.new next to it. A library that does not compile scores 0.
"""
import glob, json, os, re, shutil, subprocess, sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import cutcompile

repo, tests, logs = sys.argv[1:4]
hid = os.path.join(tests, "hidden")
crate = os.path.join(repo, "minijinja")
shutil.rmtree(os.path.join(crate, "tests"), ignore_errors=True)
shutil.copytree(os.path.join(hid, "minijinja", "tests"), os.path.join(crate, "tests"))
# the workspace members next to the crate are not part of this task
open(os.path.join(repo, "Cargo.toml"), "w").write(
    '[workspace]\nmembers = ["minijinja"]\nresolver = "2"\n\n[profile.dev.package.insta]\nopt-level = 3\n')
for lock in ("Cargo.lock", os.path.join("minijinja", "Cargo.lock")):
    p = os.path.join(repo, lock)
    if os.path.exists(p):
        os.remove(p)
import tempfile
env = dict(os.environ, CARGO_NET_OFFLINE="true", INSTA_FORCE_PASS="1", INSTA_UPDATE="new",
           CARGO_TARGET_DIR=tempfile.mkdtemp(prefix="cargo-target-"))

ok, removed, msg = cutcompile.cut_until_compiles(repo, crate, env)
open(os.path.join(logs, "removed_tests.txt"), "w").write(chr(10).join(removed))
if not ok:
    json.dump({"reward": 0.0, "error": msg}, open(os.path.join(logs, "score.json"), "w"))
    sys.exit(0)

log = os.path.join(logs, "test.log")
with open(log, "w") as fh:
    try:
        subprocess.run(["cargo", "test", "--offline", "--all-features", "--no-fail-fast", "--tests"], cwd=crate,
                       stdout=fh, stderr=subprocess.STDOUT, timeout=2400, env=env)
    except subprocess.TimeoutExpired:
        pass

status = {}
cur = "?"
run_pat = re.compile(r"^\s+Running (\S+)")
test_pat = re.compile(r"^test (\S+) \.\.\. (ok|FAILED|ignored)")
for line in open(log, encoding="utf-8", errors="replace"):
    m = run_pat.match(line)
    if m:
        cur = os.path.basename(m.group(1)).replace(".rs", "")
        continue
    m = test_pat.match(line)
    if m and m.group(2) != "ignored":
        status["%s::%s" % (cur, m.group(1))] = "passed" if m.group(2) == "ok" else "failed"

expected_fns = json.load(open(os.path.join(tests, "expected_fns.json")))


def snap_content(d):
    """The text of a snapshot entry of a .pending-snap line (None when absent)."""
    if not isinstance(d, dict):
        return None
    return json.dumps(d.get("snapshot"), sort_keys=True)


# Inline snapshots (`assert_snapshot!(x, @"...")`): in force-pass mode a mismatch does not fail the test function but is
# written to tests/.<file>.rs.pending-snap. A function with such a mismatch counts as failed.
for pf in glob.glob(os.path.join(crate, "tests", ".*.rs.pending-snap")):
    b = os.path.basename(pf)[1:-len(".rs.pending-snap")]
    src_path = os.path.join(crate, "tests", b + ".rs")
    if not os.path.exists(src_path):
        continue
    src = open(src_path, encoding="utf-8", errors="replace").read().split(chr(10))
    shutil.copy(pf, os.path.join(logs, os.path.basename(pf).lstrip(".")))
    for raw in open(pf, encoding="utf-8", errors="replace"):
        try:
            ent = json.loads(raw)
        except ValueError:
            continue
        new, old = snap_content(ent.get("new")), snap_content(ent.get("old"))
        if new is None or new == old:
            continue
        line = int(ent.get("line") or 0)
        fn = None
        for i in range(min(line, len(src)) - 1, -1, -1):
            m = re.match(r"^(?:pub\s+)?(?:async\s+)?fn\s+(\w+)", src[i])
            if m:
                fn = m.group(1)
                break
        if fn and "%s::%s" % (b, fn) in status:
            status["%s::%s" % (b, fn)] = "failed"
            print("inline snapshot mismatch:", b, fn, "line", line)

snapdir = os.path.join(crate, "tests", "snapshots")
news = {os.path.basename(f)[: -len(".new")] for f in glob.glob(os.path.join(snapdir, "*.snap.new"))}
whole_binary_ok = {
    b: all(status.get("%s::%s" % (b, n)) == "passed" for n in names) for b, names in expected_fns.items()
}
for f in glob.glob(os.path.join(snapdir, "*.snap")):
    b = os.path.basename(f)
    owner = b.split("__")[0]
    # a file snapshot `<binary>__<name>[@<input>].snap` is written by the test function `test_<name>` of that binary;
    # it passes when that function passed and wrote no .snap.new (other functions of the binary do not matter)
    fn = "test_" + b[len(owner) + 2:].split("@")[0].replace(".snap", "")
    if fn in expected_fns.get(owner, []):
        ok_owner = status.get("%s::%s" % (owner, fn)) == "passed"
    else:
        ok_owner = whole_binary_ok.get(owner, False)
    status["snap::" + b] = "failed" if (b in news or not ok_owner) else "passed"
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
