"""Cut test code that does not compile out of a Java test tree.

An error inside a method removes just that method (with the annotations and comments directly above it);
an error anywhere else in a file (imports, fields, class level) removes the whole file.
"""
import os
import re
import subprocess

NL = chr(10)


def find_spans(text):
    """Brace blocks as (open_line, close_line, depth_before), ignoring braces in comments, strings and chars."""
    spans = []
    stack = []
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
            if text[j:j + 3] == '"' * 3:
                state = "text"
                j += 3
                continue
            if c == '"':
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
            elif state == "text":
                if text[j:j + 3] == '"' * 3:
                    state = None
                    j += 2
            elif c == chr(92):
                j += 1
            elif state == "str" and c == '"':
                state = None
            elif state == "chr" and c == "'":
                state = None
        j += 1
    return spans


def method_span(lines, spans, err_line):
    """(start, end) line indexes of the innermost method block containing err_line, or None."""
    best = None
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
    if "(" not in sig or re.search(r"\b(class|interface|enum|record)\b", lines[o]):
        return None
    start = k
    while start > 0 and re.match(r"\s*(@|//|\*|/\*)", lines[start - 1]):
        start -= 1
    return start, e


def cut_until_compiles(repo, max_rounds=25):
    """Returns (ok, removed_descriptions, message)."""
    removed = []
    pat = re.compile(r"/src/test/java/([^\s:\[\]]+[.]java):\[(\d+),")
    for _ in range(max_rounds):
        p = subprocess.run(["mvn", "-o", "-B", "-q", "test-compile"], cwd=repo, capture_output=True, text=True, timeout=900)
        if p.returncode == 0:
            return True, removed, ""
        errs = pat.findall(p.stdout + p.stderr)
        if not errs:
            return False, removed, "main sources do not compile"
        byfile = {}
        for f, ln in errs:
            byfile.setdefault(f, set()).add(int(ln) - 1)
        for f, lns in byfile.items():
            fp = os.path.join(repo, "src", "test", "java", f)
            if not os.path.exists(fp):
                continue
            text = open(fp, encoding="utf8").read()
            lines = text.split(NL)
            spans = find_spans(text)
            cuts = []
            whole = False
            for ln in sorted(lns):
                sp = method_span(lines, spans, ln)
                if sp is None:
                    whole = True
                    break
                cuts.append(sp)
            if whole:
                os.remove(fp)
                removed.append(f)
                continue
            drop = set()
            for a, b in cuts:
                drop.update(range(a, b + 1))
            open(fp, "w", encoding="utf8").write(NL.join(l for i, l in enumerate(lines) if i not in drop))
            removed.append("%s (%d methods)" % (f, len(cuts)))
    return False, removed, "tests do not compile"
