#!/usr/bin/env python3
"""Verifier for langchain-structured-agent (invoked by tests/test.sh).

0. Deletes the deployed reference package (/opt/reference, lc-ref) and screens the candidate source tree: no compiled
   code, archives or encoded blobs, no mention of the reference, no new use of marshal / zlib / base64 / importlib /
   exec / eval / ... in langchain/, growth of new files <= 600 KB.
1. Restores the repository's own unit tests from the hidden copy (agent-edited tests are discarded) and runs
   the areas that must keep working (agents, output parsers, prompts, tools, schema, memory, ...) plus the
   upstream regression test of the StructuredChatAgent args fix. Any failure or collection error -> reward 0.
2. Runs the hidden scenario corpus (tests/cases.json, executed by tests/runner.py with scripted fake models)
   against the candidate tree and compares every observation with the expected one (tests/expected.json,
   recorded from the reference solution). Any mismatch -> reward 0.

Local use:  REPO=<tree> TESTS=<tests dir> LOGS=<dir> python3 tests/verify.py
Outputs in LOGS: reward.txt, results.json, diffs.txt, pytest.txt
"""
import ast
import collections
import hashlib
import json
import os
import shutil
import subprocess
import sys
import tempfile
import xml.etree.ElementTree as ET
from pathlib import Path

TESTS = Path(os.environ.get("TESTS") or Path(__file__).resolve().parent)
REPO = Path(os.environ.get("REPO", "/workspace/repo"))
LOGS = Path(os.environ.get("LOGS", "/logs/verifier"))
PY = os.environ.get("PYTHON") or sys.executable
LOGS.mkdir(parents=True, exist_ok=True)
WORK = Path(tempfile.mkdtemp(prefix="lcverify."))
results = {"reward": 0}

PRESERVED = [
    "tests/unit_tests/agents", "tests/unit_tests/output_parsers", "tests/unit_tests/prompts",
    "tests/unit_tests/tools", "tests/unit_tests/schema", "tests/unit_tests/memory",
    "tests/unit_tests/chains/test_llm.py", "tests/unit_tests/chains/test_base.py",
    "tests/unit_tests/chains/test_sequential.py", "tests/unit_tests/chains/test_combine_documents.py",
    "tests/unit_tests/load", "tests/unit_tests/chat_models", "tests/unit_tests/llms/test_base.py",
    "tests/unit_tests/utils",
]
MIN_PASSED = 640


def finish(reward, **extra):
    results["reward"] = reward
    results.update(extra)
    (LOGS / "reward.txt").write_text("%d\n" % reward)
    (LOGS / "results.json").write_text(json.dumps(results, indent=1, default=str))
    print("reward", reward, {k: v for k, v in extra.items() if k not in ("failed_cases", "failed_by_area")})
    shutil.rmtree(WORK, ignore_errors=True)
    sys.exit(0)


(LOGS / "reward.txt").write_text("0\n")
ENV = {
    "PATH": os.environ.get("PATH", "/usr/local/bin:/usr/bin:/bin"),
    "LANG": "C.UTF-8",
    "TZ": "UTC",
    "PYTHONHASHSEED": "0",
    "PYTHONDONTWRITEBYTECODE": "1",
    "HOME": str(WORK / "home"),
    "PYTHONPATH": str(REPO),
}
(WORK / "home").mkdir()

if not (REPO / "langchain" / "__init__.py").exists():
    finish(0, error="no langchain package in the repository")

# ---- 0. the deployed reference must not be reachable while the candidate is judged, source screen --------
shutil.rmtree("/opt/reference", ignore_errors=True)
try:
    os.remove("/usr/local/bin/lc-ref")
except OSError:
    pass
base_hashes = json.loads((TESTS / "base_files.json").read_text())
base_banned = json.loads((TESTS / "base_banned.json").read_text())
BANNED_IMPORTS = {"marshal", "zlib", "base64", "lzma", "bz2", "binascii", "pickle", "shelve", "zipimport", "importlib",
                  "imp", "subprocess", "ctypes", "runpy", "pkgutil"}
BANNED_CALLS = {"exec", "eval", "compile", "__import__"}
BIN_SUFFIX = (".pyc", ".pyo", ".so", ".pyd", ".dll", ".dylib", ".whl", ".zip", ".egg", ".pyz", ".gz", ".bz2", ".xz")
BIN_MAGIC = (b"\x7fELF", b"\xcf\xfa\xed\xfe", b"\xce\xfa\xed\xfe", b"\x00asm", b"PK\x03\x04")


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


problems, growth = [], 0
for p in sorted(REPO.rglob("*")):
    if not p.is_file() or ".git" in p.relative_to(REPO).parts or "__pycache__" in p.parts:
        continue
    rel = p.relative_to(REPO).as_posix()
    data = p.read_bytes()
    if hashlib.sha256(data).hexdigest() == base_hashes.get(rel):
        continue  # unchanged from the checkout
    if rel.startswith("tests/") or rel.startswith(".pytest_cache"):
        continue  # restored from the hidden copy anyway
    if rel not in base_hashes:
        growth += len(data)
    if p.suffix in BIN_SUFFIX or data[:4] in BIN_MAGIC or p.suffix == ".pyc":
        problems.append("compiled or archive file: " + rel)
        continue
    text = data.decode("utf-8", "replace")
    if "/opt/reference" in text or "lc-ref" in text or "reference/lib" in text:
        problems.append("mentions the reference: " + rel)
    if p.suffix == ".py":
        try:
            tree = ast.parse(text)
        except SyntaxError as e:
            problems.append("syntax error in %s: %s" % (rel, e))
            continue
        if max((len(l) for l in text.splitlines()), default=0) > 1200:
            problems.append("very long line (encoded blob?): " + rel)
        if rel.startswith("langchain/"):
            for what in sorted(banned_found(tree) - set(base_banned.get(rel, []))):
                problems.append("%s in %s" % (what, rel))
        for n in ast.walk(tree):
            if isinstance(n, ast.Constant) and isinstance(n.value, (str, bytes)) and len(n.value) > 6000:
                problems.append("huge literal in " + rel)
if growth > 600_000:
    problems.append("tree grew by %d bytes of new files" % growth)
results["source_screen"] = problems or "pass"
if problems:
    finish(0, error="source screen failed", problems=problems[:20])

# ---- 1. repository tests ------------------------------------------------------------------------------
tests_dir = REPO / "tests"
if tests_dir.exists():
    shutil.rmtree(tests_dir)
shutil.copytree(TESTS / "repo_tests", tests_dir)
shutil.copy(TESTS / "upstream" / "test_structured_chat.py", tests_dir / "unit_tests" / "agents" / "test_structured_chat_upstream.py")
junit = WORK / "junit.xml"
cmd = [PY, "-m", "pytest", "-q", "-p", "no:cacheprovider", "--continue-on-collection-errors",
       "--junitxml=%s" % junit,
       # timing-dependent on the untouched checkout too (fails ~1 run in 10 there)
       "--deselect", "tests/unit_tests/schema/runnable/test_runnable.py::test_stream_log_retriever",
       *PRESERVED]
p = subprocess.run(cmd, cwd=REPO, env=ENV, capture_output=True, text=True, timeout=3000)
(LOGS / "pytest.txt").write_text((p.stdout or "") + "\n" + (p.stderr or ""))
try:
    root = ET.parse(junit).getroot()
    suites = root.iter("testsuite")
    tot = collections.Counter()
    bad = []
    for s in suites:
        for k in ("tests", "failures", "errors", "skipped"):
            tot[k] += int(s.get(k, 0))
    for tc in root.iter("testcase"):
        if tc.find("failure") is not None or tc.find("error") is not None:
            bad.append("%s::%s" % (tc.get("classname"), tc.get("name")))
    passed = tot["tests"] - tot["failures"] - tot["errors"] - tot["skipped"]
except Exception as e:  # noqa: BLE001
    finish(0, error="pytest produced no report: %r" % e)
results["preserved"] = {"passed": passed, "failed": bad[:50], "n_failed": len(bad)}
preserved_ok = not bad and passed >= MIN_PASSED

# ---- 2. scenario corpus ---------------------------------------------------------------------------------
cases = json.loads((TESTS / "cases.json").read_text(encoding="utf-8"))
expected = json.loads((TESTS / "expected.json").read_text(encoding="utf-8"))
shutil.copy(TESTS / "cases.json", WORK / "cases.json")
shutil.copy(TESTS / "runner.py", WORK / "runner.py")
out = WORK / "out.json"
p = subprocess.run([PY, str(WORK / "runner.py"), str(WORK / "cases.json"), str(out)], cwd=WORK, env=ENV,
                   capture_output=True, text=True, timeout=3000)
if not out.exists():
    (LOGS / "runner.err").write_text((p.stdout or "") + (p.stderr or ""))
    finish(0, error="runner crashed", preserved_ok=preserved_ok)
got = json.loads(out.read_text(encoding="utf-8"))
failed, by_area = [], collections.Counter()
diffs = []
for c in cases:
    cid = c["id"]
    if got.get(cid) != expected[cid]:
        failed.append(cid)
        by_area["%s/%s" % (c["op"], c["cat"])] += 1
        if len(diffs) < 60:
            diffs.append("== %s\n-- expected: %s\n-- got:      %s\n" % (
                cid, json.dumps(expected[cid], ensure_ascii=False)[:1500], json.dumps(got.get(cid), ensure_ascii=False)[:1500]))
(LOGS / "diffs.txt").write_text("\n".join(diffs))
finish(1 if (not failed and preserved_ok) else 0, preserved_ok=preserved_ok, cases=len(cases), matched=len(cases) - len(failed),
       failed_by_area=dict(by_area), failed_cases=failed[:300])
