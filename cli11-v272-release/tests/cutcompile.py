"""Cut test code that does not compile out of a C++ (Catch2) test tree.

An error inside a TEST_CASE block removes just that test case (with the comments directly above it);
an error anywhere else in a test file (includes, helpers, fixtures) removes the whole file; errors in the
library (include/, src/) are fatal.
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
    raw_end = None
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
            if c == "/" and nxt == "*":
                state = "block"
                j += 2
                continue
            m = re.match(r'(?:u8|u|U|L)?R"([^ ()\\\t\n]{0,16})\(', text[j:j + 24]) if c in "RuULl" else None
            if m and (j == 0 or not (text[j - 1].isalnum() or text[j - 1] == "_")):
                raw_end = ")" + m.group(1) + Q
                state = "raw"
                j += m.end()
                continue
            if c == Q:
                state = "str"
            elif c == "'":
                prev = text[j - 1] if j > 0 else ""
                if prev.isalnum():
                    pass  # digit separator
                else:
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
            if state == "line":
                if c == NL:
                    state = None
            elif state == "block":
                if c == "*" and nxt == "/":
                    state = None
                    j += 1
            elif state == "raw":
                if text.startswith(raw_end, j):
                    state = None
                    j += len(raw_end) - 1
            elif c == BS:
                j += 1
            elif state == "str" and c == Q:
                state = None
            elif state == "chr" and c == "'":
                state = None
        j += 1
    return spans


def test_case_span(lines, spans, err_line):
    """(start, end) lines of the TEST_CASE-style block containing err_line, or None."""
    best = None
    for o, e, d in spans:
        if o <= err_line <= e:
            k = o
            hdr = lines[o]
            while "TEST_CASE" not in hdr and "SCENARIO" not in hdr and k > o - 6 and k > 0:
                k -= 1
                hdr = lines[k]
            if ("TEST_CASE" in hdr or "SCENARIO" in hdr) and (best is None or o >= best[0]):
                best = (k, e)
    if best is None:
        return None
    start = best[0]
    while start > 0 and re.match(r"\s*(//|\*|/\*)", lines[start - 1]):
        start -= 1
    return start, best[1]


def cut_until_compiles(repo, build_dir, test_dir, max_rounds=30):
    """Returns (ok, removed_descriptions, message). Re-runs the build until it succeeds."""
    removed = []
    pat = re.compile(r"(/[^\s:()]+[.](?:cpp|hpp|h|cc|cppm|ixx)):(\d+):(\d+): (?:fatal )?error")
    for _ in range(max_rounds):
        p = subprocess.run(["cmake", "--build", build_dir, "-j8", "--", "-k", "0"], cwd=repo, capture_output=True,
                           text=True, timeout=3000)
        if p.returncode == 0:
            return True, removed, ""
        out_lines = (p.stdout + p.stderr).split(NL)
        req = re.compile(r"(/[^\s:()]+[.](?:cpp|hpp|h|cc)):(\d+):(\d+):\s+required from")
        errs = []
        last_err = -1
        for idx, line in enumerate(out_lines):
            m = pat.search(line)
            if not m:
                continue
            f, ln = m.group(1), m.group(2)
            if not f.startswith(test_dir) and not f.startswith(repo):
                # an error reported inside a system header: blame the test code that instantiated it
                origin = None
                for back in range(idx - 1, last_err, -1):
                    r = req.search(out_lines[back])
                    if r and r.group(1).startswith(test_dir):
                        origin = (r.group(1), r.group(2))
                        break
                if origin is None:
                    return False, removed, "library sources do not compile: " + f
                f, ln = origin
            errs.append((f, ln, "0"))
            last_err = idx
        if not errs:
            return False, removed, "build failed without a source error"
        lib = [e for e in errs if not e[0].startswith(test_dir)]
        if lib:
            return False, removed, "library sources do not compile: " + lib[0][0]
        byfile = {}
        for f, ln, _col in errs:
            byfile.setdefault(f, set()).add(int(ln) - 1)
        for fp, lns in byfile.items():
            if not os.path.exists(fp):
                continue
            text = open(fp, encoding="utf-8", errors="replace").read()
            lines = text.split(NL)
            spans = find_spans(text)
            cuts, whole = [], fp.endswith((".hpp", ".h"))
            if not whole:
                for ln in sorted(lns):
                    sp = test_case_span(lines, spans, ln)
                    if sp is None:
                        whole = True
                        break
                    cuts.append(sp)
            rel = os.path.relpath(fp, repo)
            if whole:
                open(fp, "w").write("// removed: did not compile against the submitted library" + NL)
                removed.append(rel)
                continue
            drop = set()
            for a, b in cuts:
                drop.update(range(a, b + 1))
            open(fp, "w", encoding="utf-8", newline="").write(NL.join(l for i, l in enumerate(lines) if i not in drop))
            removed.append("%s (%d cases)" % (rel, len(cuts)))
    return False, removed, "tests do not compile"
