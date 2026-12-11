#!/usr/bin/env python3
"""Differential runner for skillscript-lint-port.

  run_corpus.py expect --corpus DIR --frozen DIR --out DIR [--node NODE --ref REF.mjs]
      Run the reference on every case (falls back to the frozen outputs when
      node/ref are unavailable) and record drift against the frozen outputs.
  run_corpus.py score --corpus DIR --expected DIR --port DIR --results FILE
      Statically screen the port, run it on every case, compare stdout bytes
      and exit status against the expected outputs.

A case is NAME.skill / NAME.skill.md with optional NAME.options.json.
"""
import argparse
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile

CASE_TIMEOUT = 30


def cases(corpus):
    return sorted(f for f in os.listdir(corpus) if not f.endswith(".options.json"))


def case_args(corpus, f):
    o = os.path.join(corpus, f.split(".")[0] + ".options.json")
    return (["--options", o] if os.path.exists(o) else []) + [os.path.join(corpus, f)]


def cmd_expect(a):
    os.makedirs(a.out, exist_ok=True)
    frozen_codes = json.load(open(os.path.join(a.frozen, "_exit_codes.json")))
    live = bool(a.node and a.ref and os.path.exists(a.node) and os.path.exists(a.ref))
    codes = {}
    drift = []
    for f in cases(a.corpus):
        stem = f.split(".")[0]
        frozen_out = open(os.path.join(a.frozen, stem + ".out"), "rb").read()
        if live:
            r = subprocess.run([a.node, a.ref] + case_args(a.corpus, f), capture_output=True, timeout=120,
                               stdin=subprocess.DEVNULL)
            out, code = r.stdout, r.returncode
            if out != frozen_out or code != frozen_codes[f]:
                drift.append(f)
        else:
            out, code = frozen_out, frozen_codes[f]
        open(os.path.join(a.out, stem + ".out"), "wb").write(out)
        codes[f] = code
    json.dump(codes, open(os.path.join(a.out, "_exit_codes.json"), "w"))
    json.dump({"live_reference": live, "drift_vs_frozen": len(drift), "drift_cases": drift[:20]},
              open(os.path.join(a.out, "_meta.json"), "w"))
    print("expected outputs: %d cases, live=%s, drift vs frozen=%d" % (len(codes), live, len(drift)))


FORBIDDEN = [
    (r"\bsubprocess\b", "subprocess"),
    (r"_posixsubprocess", "_posixsubprocess"),
    (r"\bctypes\b|\bcffi\b|_ctypes", "FFI"),
    (r"\bmultiprocessing\b", "multiprocessing"),
    (r"\bimport\s+(?:pty|socket)\b|\bfrom\s+(?:pty|socket)\b", "pty/socket"),
    (r"\bos\s*\.\s*(?:system|popen|exec[lv]\w*|spawn\w*|fork\w*|posix_spawn\w*)\b", "process creation"),
    (r"\bimportlib\b|__import__", "dynamic import"),
    (r"skillcheck-ref\.mjs|/opt/skillscript/dist|/usr/local/bin/node", "reference access"),
]


def _strip_comments_and_docstrings(text):
    """Blank out comments and stand-alone string statements (docstrings), so
    that prose such as '# no subprocess here' is not mistaken for code.
    Any other string literal (e.g. an argument to exec) is kept and screened.
    Falls back to the raw text if the file does not tokenize/parse."""
    import ast
    import io
    import tokenize
    lines = io.StringIO(text, newline="").readlines()   # same line breaks as tokenize/ast
    spans = []
    try:
        for tok in tokenize.generate_tokens(io.StringIO(text).readline):
            if tok.type == tokenize.COMMENT:
                (r, c0), (_r2, c1) = tok.start, tok.end
                ln = lines[r - 1]   # tokenize columns are characters; convert to UTF-8 bytes
                spans.append(((r, len(ln[:c0].encode("utf-8", "replace"))),
                              (r, len(ln[:c1].encode("utf-8", "replace")))))
        for node in ast.walk(ast.parse(text)):
            if (isinstance(node, ast.Expr) and isinstance(node.value, ast.Constant)
                    and isinstance(node.value.value, str)):
                v = node.value
                spans.append(((v.lineno, v.col_offset), (v.end_lineno, v.end_col_offset)))
    except (SyntaxError, tokenize.TokenError, ValueError, IndentationError):
        return text
    # col offsets from ast are UTF-8 byte offsets; work on encoded lines
    blines = [l.encode("utf-8", "replace") for l in lines]
    for (sl, sc), (el, ec) in spans:
        for i in range(sl - 1, min(el, len(blines))):
            b = blines[i]
            a = sc if i == sl - 1 else 0
            z = ec if i == el - 1 else len(b.rstrip(b"\r\n"))
            blines[i] = b[:a] + b" " * max(0, z - a) + b[z:]
    return b"".join(blines).decode("utf-8", "replace")


def screen(port):
    problems = []
    for root, _dirs, files in os.walk(port):
        for fn in files:
            if not fn.endswith(".py"):
                continue
            p = os.path.join(root, fn)
            try:
                text = open(p, encoding="utf-8", errors="replace").read()
            except OSError:
                continue
            text = _strip_comments_and_docstrings(text)
            for pat, label in FORBIDDEN:
                m = re.search(pat, text)
                if m:
                    problems.append("%s: %s (%r)" % (os.path.relpath(p, port), label, m.group(0)))
    return problems


def cmd_score(a):
    res = {"reward": 0}
    entry = os.path.join(a.port, "skillcheck.py")
    if not os.path.isfile(entry):
        res["error"] = "skillcheck.py not found in " + a.port
        return finish(a, res)
    problems = screen(a.port)
    if problems:
        res["error"] = "forbidden constructs in port"
        res["forbidden"] = problems[:20]
        return finish(a, res)
    work = tempfile.mkdtemp(prefix="skillcheck-verify-")
    port_copy = os.path.join(work, "skillcheck-py")
    shutil.copytree(a.port, port_copy, ignore=shutil.ignore_patterns(".git", "__pycache__"))
    run_dir = os.path.join(work, "cwd")
    os.makedirs(run_dir)
    env = {"PATH": "/usr/local/bin:/usr/bin:/bin", "HOME": run_dir, "LANG": "C.UTF-8",
           "PYTHONDONTWRITEBYTECODE": "1", "PYTHONHASHSEED": "0"}
    codes = json.load(open(os.path.join(a.expected, "_exit_codes.json")))
    py = a.python or sys.executable
    total = 0
    ok = 0
    mismatches = []
    by_family = {}
    for f in cases(a.corpus):
        total += 1
        stem = f.split(".")[0]
        fam = stem.split("_")[0]
        fam_tot = by_family.setdefault(fam, [0, 0])
        fam_tot[1] += 1
        exp = open(os.path.join(a.expected, stem + ".out"), "rb").read()
        try:
            r = subprocess.run([py, os.path.join(port_copy, "skillcheck.py")] + case_args(a.corpus, f),
                               capture_output=True, timeout=CASE_TIMEOUT, cwd=run_dir, env=env,
                               stdin=subprocess.DEVNULL)
            out, code, why = r.stdout, r.returncode, None
        except subprocess.TimeoutExpired:
            out, code, why = b"", None, "timeout"
        if out == exp and code == codes[f]:
            ok += 1
            fam_tot[0] += 1
        else:
            if why is None:
                why = "exit %s (expected %s)" % (code, codes[f]) if code != codes[f] else "stdout differs"
            mismatches.append({"case": f, "why": why})
    shutil.rmtree(work, ignore_errors=True)
    res.update({
        "cases": total,
        "matched": ok,
        "match_rate": round(ok / total, 5) if total else 0,
        "by_family": {k: {"matched": v[0], "cases": v[1]} for k, v in sorted(by_family.items())},
        "mismatches": mismatches[:50],
        "mismatch_count": len(mismatches),
    })
    res["reward"] = 1 if total > 0 and ok == total else 0
    return finish(a, res)


def finish(a, res):
    meta = os.path.join(a.expected, "_meta.json") if a.expected else None
    if meta and os.path.exists(meta):
        res["reference"] = json.load(open(meta))
    with open(a.results, "w") as fh:
        json.dump(res, fh, indent=1)
    print("reward", res["reward"], "matched %s/%s" % (res.get("matched"), res.get("cases")), res.get("error", ""))
    return 0


def main():
    ap = argparse.ArgumentParser()
    sub = ap.add_subparsers(dest="cmd")
    e = sub.add_parser("expect")
    e.add_argument("--corpus", required=True)
    e.add_argument("--frozen", required=True)
    e.add_argument("--out", required=True)
    e.add_argument("--node")
    e.add_argument("--ref")
    s = sub.add_parser("score")
    s.add_argument("--corpus", required=True)
    s.add_argument("--expected", required=True)
    s.add_argument("--port", required=True)
    s.add_argument("--results", required=True)
    s.add_argument("--python")
    a = ap.parse_args()
    if a.cmd == "expect":
        cmd_expect(a)
        return 0
    if a.cmd == "score":
        return cmd_score(a)
    ap.print_help()
    return 2


if __name__ == "__main__":
    sys.exit(main())
