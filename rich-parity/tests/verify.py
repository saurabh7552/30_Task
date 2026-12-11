#!/usr/bin/env python3
"""Verifier for rich-parity (invoked by tests/test.sh).

1. Records the reference package's stdout and exit code for every hidden scenario (twice, to skip a
   scenario on which the reference itself is not deterministic), then deletes the reference.
2. Screens the candidate source tree (/workspace/repo): no compiled code, no encoded blobs, no
   reference lookups.
3. Runs the repo's own tests that must keep passing (tests/preserve.txt) from a restored copy.
4. Runs every scenario against the candidate and compares stdout + exit code byte for byte.

reward = 1 iff the screen passes, the preserved tests pass and every scenario matches.

Local use:  REPO=<tree> TESTS=<tests dir> LOGS=<dir> REFLIB=<dir with the reference rich pkg> KEEP_REF=1 \
            python3 tests/verify.py
"""
import ast
import concurrent.futures as cf
import difflib
import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import xml.etree.ElementTree as ET
from pathlib import Path

TESTS = Path(os.environ.get("TESTS") or Path(__file__).resolve().parent)
REPO = Path(os.environ.get("REPO", "/workspace/repo"))
LOGS = Path(os.environ.get("LOGS", "/logs/verifier"))
REFLIB = Path(os.environ.get("REFLIB", "/opt/reference/lib"))
KEEP_REF = os.environ.get("KEEP_REF") == "1"
PY = os.environ.get("PYTHON") or sys.executable
LOGS.mkdir(parents=True, exist_ok=True)
WORK = Path(tempfile.mkdtemp(prefix="parity."))

results = {"reward": 0}


def finish(reward, **extra):
    results["reward"] = reward
    results.update(extra)
    (LOGS / "reward.txt").write_text("%d\n" % reward)
    (LOGS / "results.json").write_text(json.dumps(results, indent=1, default=str))
    print("reward", reward, {k: v for k, v in extra.items() if k not in ("failed_cases",)})
    shutil.rmtree(WORK, ignore_errors=True)
    sys.exit(0)


(LOGS / "reward.txt").write_text("0\n")

# ---- scenarios --------------------------------------------------------------------------------
corpus = WORK / "corpus"
shutil.copytree(TESTS / "corpus", corpus)
cases = [l.split("\t")[0] for l in (corpus / "cases.txt").read_text().splitlines() if l.strip()]

BASE_ENV = {
    "PATH": os.environ.get("PATH", "/usr/local/bin:/usr/bin:/bin"),
    "LANG": "C.UTF-8",
    "TZ": "UTC",
    "PYTHONHASHSEED": "0",
    "PYTHONDONTWRITEBYTECODE": "1",
    "PYTHONUNBUFFERED": "",
    "HOME": str(WORK / "home"),
}
(WORK / "home").mkdir()


shutil.copy(TESTS / "runner.py", corpus / "runner.py")


def run_all(lib, repeat=1):
    """Run every scenario against the rich tree in `lib`; returns {id: [(stdout, code, stderr tail)] * repeat}."""
    workers = 4
    chunks = [cases[i::workers] for i in range(workers)]
    res = {sid: [] for sid in cases}
    for rep in range(repeat):
        outdir = WORK / ("out-%s-%d" % (lib.name, rep))
        outdir.mkdir(parents=True, exist_ok=True)
        procs = []
        for k, chunk in enumerate(chunks):
            env = dict(BASE_ENV, PYTHONPATH=str(lib))
            procs.append(subprocess.Popen(
                [PY, "-X", "utf8", str(corpus / "runner.py"), str(corpus), str(outdir)] + chunk,
                cwd=corpus, env=env, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.STDOUT))
        for pr in procs:
            try:
                o, _ = pr.communicate(timeout=2400)
            except subprocess.TimeoutExpired:
                pr.kill()
                o = b"runner timeout"
            if pr.returncode != 0:
                (LOGS / "runner-crash.txt").write_bytes(o[-4000:])
        for sid in cases:
            try:
                out = (outdir / (sid + ".out")).read_bytes()
                code = int((outdir / (sid + ".code")).read_text().strip())
                err = (outdir / (sid + ".err")).read_bytes()[-600:]
            except (OSError, ValueError):
                out, code, err = b"", 255, b"no result"
            res[sid].append((out, code, err))
    return res


# ---- 1. reference outputs ---------------------------------------------------------------------
if not (REFLIB / "rich").is_dir():
    finish(0, error="reference package not found")
refcopy = WORK / "ref"
shutil.copytree(REFLIB, refcopy)
if not KEEP_REF:
    shutil.rmtree(REFLIB.parent if REFLIB.name == "lib" else REFLIB, ignore_errors=True)
    try:
        os.remove("/usr/local/bin/rich-ref")
    except OSError:
        pass
ref = run_all(refcopy, repeat=2)
shutil.rmtree(refcopy, ignore_errors=True)
for rep in range(2):  # the expected outputs are kept in memory only, so candidate code cannot read them from disk
    shutil.rmtree(WORK / ("out-%s-%d" % (refcopy.name, rep)), ignore_errors=True)
skip = set()
for sid, (a, b) in ref.items():
    if a[:2] != b[:2]:
        skip.add(sid)
        print("reference nondeterministic, scenario skipped:", sid)
    elif a[1] != 0:
        skip.add(sid)
        print("reference failed, scenario skipped:", sid, a[2].decode("utf-8", "replace")[-200:])
if len(skip) > 3:
    finish(0, error="reference unstable on %d scenarios (verifier bug)" % len(skip))

# ---- 2. source screen -------------------------------------------------------------------------
if not REPO.is_dir():
    finish(0, error="repo not found")
src = WORK / "src"
shutil.copytree(REPO, src, ignore=shutil.ignore_patterns(".git", "__pycache__", ".pytest_cache", "*.egg-info"))
base_hashes = json.loads((TESTS / "base_files.json").read_text())
base_banned = json.loads((TESTS / "base_banned.json").read_text())
PYC_MAGIC = re.compile(rb"^[\x00-\xff]{2}\r\n")  # python magic numbers end with \r\n at bytes 2..3
problems = []
growth = 0
for p in sorted(src.rglob("*")):
    if not p.is_file():
        continue
    rel = p.relative_to(src).as_posix()
    head = p.read_bytes()[:4]
    if p.suffix in (".pyc", ".pyo", ".so", ".pyd", ".dll", ".dylib", ".whl", ".zip", ".egg", ".pyz", ".gz", ".bz2", ".xz") or head[:4] in (b"\x7fELF", b"\xcf\xfa\xed\xfe", b"\xce\xfa\xed\xfe", b"\x00asm", b"PK\x03\x04") or (len(head) == 4 and head[2:4] == b"\r\n" and p.suffix != ".txt" and not p.suffix in (".py", ".md", ".rst", ".toml", ".cfg", ".ini", ".lock", ".yml", ".yaml", ".json", ".html", ".css", ".txt", ".bat", "")):
        problems.append("compiled or archive file: " + rel)
    if p.stat().st_size > 1_500_000 and rel not in base_hashes:
        problems.append("large new file: " + rel)
    if rel not in base_hashes:
        growth += p.stat().st_size
def banned_found(tree):
    found = set()
    for n in ast.walk(tree):
        if isinstance(n, ast.Import):
            names = {a.name.split(".")[0] for a in n.names}
        elif isinstance(n, ast.ImportFrom):
            names = {(n.module or "").split(".")[0]}
        else:
            names = set()
        for x in names & BANNED_IMPORTS:
            found.add("import " + x)
        if isinstance(n, ast.Call) and isinstance(n.func, ast.Name) and n.func.id in BANNED_CALLS:
            found.add("call " + n.func.id)
    return found


def mentions_reference(tree):
    docstrings = set()
    for n in ast.walk(tree):
        if isinstance(n, (ast.Module, ast.ClassDef, ast.FunctionDef, ast.AsyncFunctionDef)) and n.body:
            first = n.body[0]
            if isinstance(first, ast.Expr) and isinstance(first.value, ast.Constant):
                docstrings.add(id(first.value))
    for n in ast.walk(tree):
        if isinstance(n, ast.Constant) and isinstance(n.value, str) and id(n) not in docstrings:
            if "/opt/reference" in n.value or "rich-ref" in n.value or "reference/lib" in n.value:
                return True
    return False


BANNED_IMPORTS = {"marshal", "zlib", "base64", "lzma", "bz2", "binascii", "pickle", "shelve", "zipimport", "importlib", "imp", "subprocess", "ctypes", "runpy", "pkgutil"}
BANNED_CALLS = {"exec", "eval", "compile", "__import__"}
for p in sorted(src.rglob("*.py")):
    rel = p.relative_to(src).as_posix()
    text = p.read_bytes()
    if hashlib.sha256(text).hexdigest() == base_hashes.get(rel):
        continue  # unchanged from the checkout
    s = text.decode("utf-8", "replace")
    if rel.startswith("tests/"):
        continue  # tests are restored from the hidden copy anyway
    try:
        tree = ast.parse(s)
    except SyntaxError as e:
        problems.append("syntax error in %s: %s" % (rel, e))
        continue
    if mentions_reference(tree):  # string values in code only: comments and docstrings may name it
        problems.append("mentions the reference: " + rel)
    if max((len(l) for l in s.splitlines()), default=0) > 1200:
        problems.append("very long line (encoded blob?): " + rel)
    allowed = set(base_banned.get(rel, []))
    for what in sorted(banned_found(tree) - allowed):
        if rel.startswith("rich/"):
            problems.append("%s in %s" % (what, rel))
    for n in ast.walk(tree):
        if isinstance(n, ast.Constant) and isinstance(n.value, (str, bytes)) and len(n.value) > 6000:
            problems.append("huge literal in " + rel)
if growth > 600_000:
    problems.append("tree grew by %d bytes of new files" % growth)
results["source_screen"] = problems or "pass"
if problems:
    finish(0, error="source screen failed", problems=problems[:20])

# ---- 3. repo tests that must keep passing ------------------------------------------------------
shutil.rmtree(src / "tests", ignore_errors=True)
shutil.copytree(TESTS / "repo_tests", src / "tests")
preserve = [l.strip() for l in (TESTS / "preserve.txt").read_text().splitlines() if l.strip()]
junit = WORK / "junit.xml"
env = dict(BASE_ENV, PYTHONPATH=str(src))
r = subprocess.run(
    [PY, "-m", "pytest", "-q", "-p", "no:cacheprovider", "--junitxml", str(junit), "tests"],
    cwd=src, env=env, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=1200,
)
(LOGS / "pytest.txt").write_bytes(r.stdout[-20000:])
passed = set()
if junit.exists():
    for tc in ET.parse(junit).getroot().iter("testcase"):
        if not any(ch.tag in ("failure", "error", "skipped") for ch in tc):
            passed.add(tc.get("classname", "").replace(".", "/") + ".py::" + tc.get("name", ""))
            passed.add(tc.get("classname", "") + "::" + tc.get("name", ""))


def nodekey(n):
    path, _, name = n.partition("::")
    # preserve.txt holds "tests.test_x::name" or "tests.test_x.Class::name" (junit classname form)
    return n


missing = [n for n in preserve if n not in passed]
results["preserved_tests"] = {"required": len(preserve), "failing": len(missing), "first_failing": missing[:25]}

# ---- 4. differential run ------------------------------------------------------------------------
# only the rich package is put on the path, so helper modules elsewhere in the tree (not screened) cannot be used
cand = WORK / "cand"
shutil.copytree(src / "rich", cand / "rich")
got = run_all(cand, repeat=1)
passes, fails, diffs = 0, [], []
for sid in cases:
    if sid in skip:
        continue
    exp_out, exp_code, _ = ref[sid][0]
    out, code, err = got[sid][0]
    if out == exp_out and code == exp_code:
        passes += 1
    else:
        fails.append(sid)
        if len(diffs) < 14:
            a = exp_out.decode("utf-8", "replace").splitlines()
            b = out.decode("utf-8", "replace").splitlines()
            d = "\n".join(list(difflib.unified_diff(a, b, "expected", "got", lineterm="", n=1))[:24])
            diffs.append("=== %s (exit expected %s got %s)\n%s\n%s" % (sid, exp_code, code, d, err.decode("utf-8", "replace")[-300:] if code else ""))
(LOGS / "diffs.txt").write_text("\n".join(diffs))
(LOGS / "cases.txt").write_text("".join("%s %s\n" % ("FAIL" if s in fails else ("SKIP" if s in skip else "PASS"), s) for s in cases))
by_area = {}
for sid in cases:
    a = sid.split(".")[0]
    d = by_area.setdefault(a, [0, 0])
    d[0 if sid not in fails else 1] += 1
print("scenarios: %d, matched: %d, differ: %d, skipped: %d, preserved-test failures: %d" % (len(cases), passes, len(fails), len(skip), len(missing)))
reward = 1 if (not fails and not missing and passes == len(cases) - len(skip)) else 0
finish(
    reward,
    scenarios=len(cases), matched=passes, differ=len(fails), skipped_reference_unstable=sorted(skip),
    by_area={k: {"match": v[0], "differ": v[1]} for k, v in sorted(by_area.items())},
    failed_cases=fails[:60],
)
