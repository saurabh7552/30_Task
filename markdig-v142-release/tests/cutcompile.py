"""Cut test code that does not compile out of a C# test project.

An error inside a method removes just that method (with the attributes and comments directly above it);
an error anywhere else in a file (usings, fields, class level) removes the whole file.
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
            if c == "/" and nxt == "*":
                state = "block"
                j += 2
                continue
            if text[j:j + 3] == Q * 3:
                state = "raw"
                j += 3
                continue
            if c == "@" and nxt == Q:
                state = "vstr"
                j += 2
                continue
            if c == "$" and nxt == "@" and text[j + 2:j + 3] == Q:
                state = "vstr"
                j += 3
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
            if state == "line":
                if c == NL:
                    state = None
            elif state == "block":
                if c == "*" and nxt == "/":
                    state = None
                    j += 1
            elif state == "raw":
                if text[j:j + 3] == Q * 3:
                    state = None
                    j += 2
            elif state == "vstr":
                if c == Q and nxt == Q:
                    j += 1
                elif c == Q:
                    state = None
            elif c == BS:
                j += 1
            elif state == "str" and c == Q:
                state = None
            elif state == "chr" and c == "'":
                state = None
        j += 1
    return spans


def method_span(lines, spans, err_line):
    best = None
    for o, e, d in spans:
        if d >= 2 and o <= err_line <= e and (best is None or d > best[2]):
            best = (o, e, d)  # depth 2: namespace { class { method
    if best is None:
        # file-scoped namespaces put methods at depth 1
        for o, e, d in spans:
            if d >= 1 and o <= err_line <= e and (best is None or d > best[2]):
                best = (o, e, d)
    if best is None:
        return None
    o, e, _ = best
    k = o
    sig = lines[o]
    while "(" not in sig and k > o - 8 and k > 0:
        k -= 1
        sig = lines[k]
    if "(" not in sig or re.search(r"\b(class|interface|enum|record|struct|namespace)\b", lines[o]):
        return None
    start = k
    while start > 0 and re.match(r"\s*(\[|//|\*|/\*)", lines[start - 1]):
        start -= 1
    return start, e


def cut_until_compiles(repo, project, framework, test_dir, max_rounds=30):
    """Returns (ok, removed_descriptions, message). Builds `project`; errors outside test_dir are fatal."""
    removed = []
    pat = re.compile(r"(/[^\s(]+[.]cs)[(](\d+),\d+[)]: error")
    for _ in range(max_rounds):
        p = subprocess.run(["dotnet", "build", project, "-f", framework, "--no-restore", "-nologo", "-v", "q"],
                           cwd=repo, capture_output=True, text=True, timeout=1500)
        if p.returncode == 0:
            return True, removed, ""
        errs = pat.findall(p.stdout + p.stderr)
        in_tests = [(f, int(ln) - 1) for f, ln in errs if f.startswith(test_dir)]
        if not errs or len(in_tests) < len(errs):
            return False, removed, "library sources do not compile"
        byfile = {}
        for f, ln in in_tests:
            byfile.setdefault(f, set()).add(ln)
        for fp, lns in byfile.items():
            if not os.path.exists(fp):
                continue
            text = open(fp, encoding="utf-8-sig").read()
            lines = text.split(NL)
            spans = find_spans(text)
            cuts, whole = [], False
            for ln in sorted(lns):
                sp = method_span(lines, spans, ln)
                if sp is None:
                    whole = True
                    break
                cuts.append(sp)
            rel = os.path.relpath(fp, repo)
            if whole:
                os.remove(fp)
                removed.append(rel)
                continue
            drop = set()
            for a, b in cuts:
                drop.update(range(a, b + 1))
            open(fp, "w", encoding="utf-8", newline="").write(NL.join(l for i, l in enumerate(lines) if i not in drop))
            removed.append("%s (%d methods)" % (rel, len(cuts)))
    return False, removed, "tests do not compile"
