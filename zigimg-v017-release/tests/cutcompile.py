"""Cut test code that does not compile out of a Zig test tree.

An error inside a `test "..." { ... }` block removes just that test block; an error anywhere else in a test file
(top-level declarations, helpers) removes the whole file's tests; errors in the library (src/, zigimg.zig) are fatal.
"""
import os
import re
import subprocess

NL = chr(10)
BS = chr(92)
Q = chr(34)


def find_spans(text):
    """Brace blocks as (open_line, close_line, depth_before), ignoring braces in comments, strings and chars."""
    spans, stack = [], []
    depth = 0
    line_no = 0
    state = None
    j = 0
    n = len(text)
    while j < n:
        c = text[j]
        nxt = text[j + 1] if j + 1 < n else ""
        if state is None:
            if c == "/" and nxt == "/":
                state = "line"
                j += 2
                continue
            if c == BS and nxt == BS:
                state = "mline"  # multiline string line: \\ to end of line
                j += 2
                continue
            if c == Q:
                state = "str"
            elif c == "'":
                state = "chr"
            elif c == "{":
                stack.append((line_no, depth))
                depth += 1
            elif c == "}":
                depth -= 1
                if stack:
                    o, d = stack.pop()
                    spans.append((o, line_no, d))
            elif c == NL:
                line_no += 1
        else:
            if c == NL:
                line_no += 1
            if state in ("line", "mline"):
                if c == NL:
                    state = None
            elif c == BS:
                j += 1
            elif state == "str" and c == Q:
                state = None
            elif state == "chr" and c == "'":
                state = None
        j += 1
    return spans


def test_span(lines, spans, err_line):
    best = None
    for o, e, d in spans:
        if o <= err_line <= e and d == 0 and re.match(r"\s*test\b", lines[o]):
            best = (o, e)
    if best is None:
        return None
    start = best[0]
    while start > 0 and re.match(r"\s*(///|//)", lines[start - 1]):
        start -= 1
    return start, best[1]


def cut_until_compiles(repo, env, max_rounds=40):
    """Returns (ok, removed_descriptions, message)."""
    removed = []
    pat = re.compile(r"^(\S+[.]zig):(\d+):(\d+): error")
    for _ in range(max_rounds):
        p = subprocess.run(["zig", "build", "test_build_only"], cwd=repo, capture_output=True, text=True, env=env, timeout=3000)
        if p.returncode == 0:
            return True, removed, ""
        errs = []
        for line in (p.stdout + p.stderr).split(NL):
            m = pat.match(line)
            if m:
                errs.append((m.group(1), int(m.group(2)) - 1))
        if not errs:
            return False, removed, "build failed without a source error"
        for f, _ln in errs:
            norm = f.replace(BS, "/")
            if not (norm.startswith("tests/") or "/tests/" in norm):
                return False, removed, "library sources do not compile: " + f
        byfile = {}
        for f, ln in errs:
            byfile.setdefault(f, set()).add(ln)
        changed = False
        for f, lns in byfile.items():
            fp = f if os.path.isabs(f) else os.path.join(repo, f)
            if not os.path.exists(fp):
                continue
            text = open(fp, encoding="utf-8", errors="replace").read()
            lines = text.split(NL)
            spans = find_spans(text)
            cuts, whole = [], False
            for ln in sorted(lns):
                sp = test_span(lines, spans, ln)
                if sp is None:
                    whole = True
                    break
                cuts.append(sp)
            if whole:
                open(fp, "w").write("// removed: did not compile against the submitted library" + NL)
                removed.append(f)
                changed = True
                continue
            drop = set()
            for a, b in cuts:
                drop.update(range(a, b + 1))
            open(fp, "w", encoding="utf-8", newline="").write(NL.join(l for i, l in enumerate(lines) if i not in drop))
            removed.append("%s (%d tests)" % (f, len(cuts)))
            changed = True
        if not changed:
            return False, removed, "could not cut the failing tests"
    return False, removed, "tests do not compile"
