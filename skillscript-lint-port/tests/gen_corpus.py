#!/usr/bin/env python3
"""Seeded generator for the hidden skillcheck corpus.

usage: gen_corpus.py OUT_DIR [--seed N] [--count N] [--upstream DIR ...]

Families:
  gen     grammar-based random skills (frontmatter + template + targets + ops)
  mut     mutations of generated and upstream skills (CRLF, BOM, indentation,
          deleted/duplicated lines, unicode whitespace, astral chars, tabs,
          markdown wrapping)
  micro   focused micro-cases (numbers, JSON literals, collation, slicing)
Each case is NAME.skill or NAME.skill.md, optionally with NAME.options.json.
"""
import json
import os
import random
import sys

# ---------------------------------------------------------------------------
# vocabulary
# ---------------------------------------------------------------------------

IDENTS = ["R", "OUT", "ITEMS", "ITEM", "LIST", "SUMMARY", "COUNT", "MSG", "ACC", "DOC", "Q", "TOPIC", "LOCATION",
          "ISSUES", "P", "RES", "x", "y_2", "_tmp", "Name", "DATA", "BODY", "RESULT", "LINES", "IT", "ROW",
          "THRESHOLD", "NOTES", "BRIEF", "STATUS", "API_KEY", "TOKEN", "URL", "PATH"]
RESERVED = ["default", "needs", "if", "elif", "else", "foreach", "in", "not", "unsafe", "while", "for", "match",
            "try", "catch", "return"]
ENVELOPE = ["skill_name", "outputs", "transcript", "errors", "target_order", "fallbacks", "agent_delivery_receipts",
            "final_vars"]
TARGET_NAMES = ["run", "main", "fetch", "summarize", "Report", "report", "build_brief", "gather-data", "step2",
                "alpha", "Alpha", "zeta", "Zeta", "_prep", "a_b", "a-b", "a0", "ab", "B", "b", "collect", "notify_all",
                "emit-out", "x1", "X1", "load", "parse_it", "deliver", "Final", "cleanup", "z9", "__init", "mid-step"]
TOOLS = ["search_issues", "get_current_user", "data_read", "data_write", "llm", "json_parse", "execute_skill",
         "query", "fetch_page", "write_note", "delete_record", "update_status", "list_items", "create_ticket",
         "amp_olsen_task", "skill_write", "my_data_write_v2", "get", "set_flag", "noop"]
CONNECTORS = ["youtrack", "ddg", "memory", "calendar", "llm", "web", "amp", "store", "gh", "slack"]
FILTERS = ["url", "shell", "json", "trim", "length", "fallback", "isodate", "contains", "head", "tail", "lines", "pluck",
           "upper", "first", "json_parse", "default", "lower"]
WORDS = ["the", "quick", "report", "for", "today", "status:", "ok", "Summary", "notes", "weather", "in", "issue",
         "count", "is", "done", "—", "café", "naïve", "über", "日本", "résumé", "x=1", "a,b", "key:value", "it's",
         "\"quoted\"", "'single'", "50%", "#tag", "e.g.", "->", "=>", "[list]", "{obj}", "(paren)", "3:30", "PM"]
UNI_WS = [" ", " ", "　", "﻿", "\u0085", "\u001c", " ", " ", "\u000b", "\u000c"]
ASTRAL = ["😀", "🚀", "𝔘", "🧪", "👩‍💻", "🇯🇵"]


class G(object):
    def __init__(self, rng):
        self.r = rng
        self.vars = []
        self.bound = []

    def chance(self, p):
        return self.r.random() < p

    def pick(self, seq):
        return self.r.choice(seq)

    def ident(self):
        if self.chance(0.04):
            return self.pick(RESERVED)
        if self.chance(0.03):
            return self.pick(["café", "naïve", "Ünit", "xé"])
        return self.pick(IDENTS)

    def known_var(self):
        pool = self.vars + self.bound
        if pool and self.chance(0.8):
            return self.pick(pool)
        return self.ident()

    def words(self, lo=1, hi=8):
        out = [self.pick(WORDS) for _ in range(self.r.randint(lo, hi))]
        if self.chance(0.08):
            out.insert(self.r.randint(0, len(out)), self.pick(ASTRAL))
        return " ".join(out)

    def long_text(self):
        # long enough to cross the 40/60 code-unit truncation points, often
        # with an astral character straddling the boundary
        base = self.words(6, 14)
        if self.chance(0.5):
            k = self.r.randint(35, 62)
            pad = ("abcdefghij" * 7)[:max(0, k - 1)]
            base = pad + self.pick(ASTRAL) + " " + base
        return base

    # -- references / substitutions --------------------------------------
    def ref(self, allow_filter=True, allow_dotted=True, legacy=None):
        name = self.known_var()
        if allow_dotted and self.chance(0.18):
            seg = self.pick(["field", "items", "0", "final_vars.X", "transcript", "outputs", "text", "a.b", "SUMMARY",
                             "id", "1"])
            name = name + "." + seg
        chain = ""
        if allow_filter and self.chance(0.25):
            for _ in range(self.r.randint(1, 2)):
                f = self.pick(FILTERS)
                if f in ("fallback", "contains", "default") or self.chance(0.1):
                    chain += self.pick(["|", " | ", "|"]) + f + self.pick([':"x"', ': "none"', ':"${IT.url}"', ':""'])
                else:
                    chain += self.pick(["|", " | "]) + f
        if legacy is None:
            legacy = self.chance(0.2)
        if legacy:
            return "$(" + name + chain + ")"
        return "${" + name + chain + "}"

    def value_literal(self):
        c = self.r.random()
        if c < 0.12:
            return '"' + self.words() + '"'
        if c < 0.2:
            return "'" + self.words() + "'"
        if c < 0.26:
            return self.pick(["[]", "[1, 2]", '[{"id":"X","status":"open"}]', ' [ {"a":1} ]', '{"k": "v"}', "{}"])
        if c < 0.33:
            return self.pick(["0", "-3", "42", "3.14", "true", "false", "null", "1e5", "007"])
        if c < 0.45:
            return self.ref()
        if c < 0.5:
            return '"line1\\nline2\\t\\"q\\" \\\\ end"'
        if c < 0.55:
            return '"""' + self.words() + '"""'
        if c < 0.6:
            ind = self.pick(["    ", "  ", "\t", "        "])
            return '"""\n' + ind + self.words() + "\n" + ind + "  " + self.words() + "\n" + ind + '"""'
        if c < 0.64:
            return '"' + self.pick(["Bearer abcdefghijklmnopqrstuvwxyz0123", "sk-ABCDEFGHIJKLMNOPQRSTUVWX", "token=abc",
                                    "ghp_aaaaaaaaaaaaaaaaaaaaaaaa", "eyJhbGciOiJIUzI1.eyJzdWIi.sig", "password: hunter2"]) + '"'
        if c < 0.68:
            return '"{{secret.' + self.pick(["API_KEY", "GH", "x", "${VAR}", "", "A B"]) + '}}"'
        if c < 0.72:
            return self.long_text()
        return self.words()

    # -- conditions ---------------------------------------------------------
    def simple_cond(self):
        c = self.r.random()
        if c < 0.25:
            return self.ref()
        if c < 0.45:
            return self.ref() + self.pick([" == ", " != ", "==", " !=  "]) + '"' + self.pick(["ok", "", "a b", "3", "x"]) + '"'
        if c < 0.55:
            return self.ref() + self.pick([" == ", " != "]) + self.ref()
        if c < 0.65:
            return self.ref() + self.pick([" < ", " > ", " <= ", " >= "]) + self.pick(['"0"', '"10"', self.ref()])
        if c < 0.72:
            return self.ref() + self.pick([" in ", " not in ", " in  "]) + self.ref(allow_filter=False)
        if c < 0.78:
            return self.ref() + ' = "' + self.pick(["ok", "x"]) + '"'
        if c < 0.84:
            return self.pick(["X", "${A} === \"b\"", "count > 3", "${A|length}.field > \"1\"", "${A} ~= \"x\"",
                              "$X == \"1\"", "${A} == 'x'", "true", "${}", "${A} == \"unterminated"])
        return "not " + self.ref()

    def cond(self, depth=0):
        if depth < 3 and self.chance(0.3):
            op = self.pick([" and ", " or ", " and  ", " or\t"])
            left = self.cond(depth + 1)
            right = self.cond(depth + 1)
            s = left + op + right
            if self.chance(0.3):
                s = "(" + s + ")"
            if self.chance(0.1):
                s = "not " + s
            return s
        return self.simple_cond()

    # -- ops ------------------------------------------------------------------
    def bind(self):
        name = self.ident() if self.chance(0.4) else self.pick(IDENTS)
        if name not in self.bound:
            self.bound.append(name)
        return name

    def trailer(self, allow_bind=True):
        s = ""
        if allow_bind and self.chance(0.6):
            s += self.pick([" -> ", " ->", "  ->  ", "->"]) + self.bind()
        if self.chance(0.2):
            s += self.pick([" (fallback: ", "(fallback:", " (fallback : "]) + self.pick(['"none"', "'n/a'", "[]", "0", '""', '"a) b"']) + ")"
        if self.chance(0.03):
            s += self.pick([" junk", " -> 9bad", " ->", " (fallback)"])
        return s

    def kwarg_value(self):
        c = self.r.random()
        if c < 0.4:
            return '"' + self.words(1, 4) + '"'
        if c < 0.55:
            return self.ref()
        if c < 0.65:
            return '"' + self.ref() + '"'
        if c < 0.72:
            return self.pick(["5", "true", "[a, b]", '{"k": 1}', "'x y'", '"a\\"b"', '""'])
        if c < 0.78:
            return '"""' + self.words() + '"""'
        if c < 0.82:
            return '"' + self.long_text() + '"'
        return self.pick(["word", "a,b", "x:y", "3:30"])

    def dollar_op(self):
        if self.chance(0.6):
            conn = self.pick(CONNECTORS) + "." if self.chance(0.45) else ""
            tool = self.pick(TOOLS)
            if self.chance(0.05):
                tool = self.pick(["Tool-X", "9bad", "a:b", "x.y.z"])
            parts = [conn + tool]
            if self.chance(0.08) and not conn:
                parts = [self.pick(CONNECTORS), self.pick(TOOLS)]
            for _ in range(self.r.randint(0, 4)):
                k = self.pick(["query", "limit", "prompt", "model", "temperature", "mode", "content", "recipients",
                               "addressed_to", "timeout", "approved", "name", "skill_name", "maxTokens", "filters",
                               "domain_tags", "connector", "min_confidence", "api_key", "inputs", "text", "token"])
                sep = self.pick(["=", "=", "=", ":", " = "]) if self.chance(0.15) else "="
                parts.append(k + sep + self.kwarg_value())
            if self.chance(0.1):
                parts.append(self.pick(["{{secret.API_KEY}}", "{{ secret.GH }}", "{{secret.${NM}}}", "Bearer abcdefghijklmnopqrstuvwxyzABCD"]))
            body = " ".join(parts)
            return "$ " + body + self.trailer()
        if self.chance(0.5):
            v = self.value_literal()
            name = self.bind() if self.chance(0.9) else self.pick(["9x", "a.b", "X", "", "X Y"])
            eq = self.pick([" = ", "=", " =", " = "]) if self.chance(0.92) else " "
            return "$set " + name + eq + v
        name = self.known_var() if self.chance(0.8) else self.bind()
        v = self.pick(["<" + self.value_literal() + ">", self.value_literal(), "= " + self.value_literal(), self.ref(), "<>"])
        return "$append " + name + " " + v

    def fn_op(self):
        fn = self.pick(["emit", "emit", "inline", "execute_skill", "shell", "shell", "file_read", "file_write", "notify",
                        "ask", "unknown_op", "Emit"])
        args = []
        if fn == "emit":
            args.append("text=" + self.kwarg_value())
            if self.chance(0.1):
                args.append('approved="ok"')
        elif fn == "inline":
            args.append('skill="' + self.pick(["child-a", "data-snippet", "helper", ""]) + '"')
        elif fn == "execute_skill":
            if self.chance(0.7):
                args.append(self.pick(["name", "skill_name"]) + '="' + self.pick(["child-a", "helper", "weather-lookup", "missing-one"]) + '"')
            if self.chance(0.1):
                args.append('skill_name="other"')
            for _ in range(self.r.randint(0, 3)):
                args.append(self.pick(["city", "topic", "inputs", "limit", "text"]) + "=" + self.kwarg_value())
        elif fn == "shell":
            c = self.r.random()
            if c < 0.45:
                cmd = self.pick(["echo", "curl -s", "cat", "ls -la", "date", "jq .", "${BIN}", "$(BIN)", "grep -c x"])
                cmd += " " + " ".join(self.pick([self.ref(), "'" + self.ref() + "'", '\\"' + self.ref() + '\\"', "file.txt",
                                                  "$$(date)", "$(date +%s)", "{{secret.API_KEY}}", "| wc -l", ">", "out.txt"])
                                      for _ in range(self.r.randint(0, 3)))
                args.append('command="' + cmd + '"')
                if self.chance(0.35):
                    args.append(self.pick(["unsafe=true", 'unsafe="true"', "unsafe=false", "unsafe=yes"]))
            elif c < 0.85:
                args.append("argv=" + self.pick([
                    '["echo", "hello world"]', '["curl", "-s", "${URL}"]', '[]', '["a", 1]', '["a" "b"]', '[echo]',
                    '["x",]', '{"a": "b"}', '"echo"', '["${BIN}", "x"]', '["a", "b\\u0041"]', '[ "ok" , "fine" ]',
                    '["unterminated]', '["😀", x]', '["a", "b", "c", "d", "e", "f", "g", "h", nul]', '["a"] trailing',
                    '["tab\there"]', '[-]', '[01]', '[1.]', '["\\x"]', '["\\u12"]', 'NaN', '["a",\n"b"]']))
                if self.chance(0.15):
                    args.append(self.pick(['command="ls"', "unsafe=true"]))
            else:
                args.append('command="' + self.pick(["rm -rf ${DIR|shell}", "echo $(" + self.known_var() + ")",
                                                     "for f in *; do echo $f; done", "echo ${" + self.known_var() + "}"]) + '"')
                args.append("unsafe=true")
        elif fn == "file_read":
            args.append('path="' + self.pick(["/tmp/x.txt", "${PATH}", "notes.md"]) + '"')
            if self.chance(0.5):
                args.append('encoding="' + self.pick(["utf8", "base64", "bas64", "${ENC}", "latin1", ""]) + '"')
        elif fn == "file_write":
            args.append('path="' + self.pick(["/tmp/out.txt", "${PATH}"]) + '"')
            args.append("content=" + self.kwarg_value())
            if self.chance(0.4):
                args.append('approved="' + self.pick(["user ok", ""]) + '"')
        elif fn == "notify":
            args.append('agent="' + self.pick(["ops", "alice@session", "${AGENT}", "bob@session-2", ""]) + '"')
            if self.chance(0.5):
                args.append("message=" + self.kwarg_value())
            if self.chance(0.4):
                args.append("connectors=" + self.pick(['["slack"]', '["a", "b"]', "[1]", "[slack]", '"x"', "[]"]))
            if self.chance(0.3):
                args.append('event_type="' + self.pick(["alert", "digest"]) + '"')
            if self.chance(0.2):
                args.append('correlation_id="c-1"')
        else:
            args.append("text=" + self.kwarg_value())
        if self.chance(0.05):
            args.append(self.pick(["noequals", '"positional"', "a = b"]))
        self.r.shuffle(args) if self.chance(0.2) else None
        sep = self.pick([", ", ",", " , ", ",\t"])
        call = fn + self.pick(["(", "(", " ("]) + sep.join(args) + (")" if self.chance(0.96) else "")
        return call + self.trailer(allow_bind=(fn != "emit" or self.chance(0.1)))

    def misc_op(self):
        return self.pick([
            "? decide whether to escalate", "?? confirm?", "> query=\"x\" -> R", "~ prompt=\"hi\" -> R",
            "& helper", "@ ls -la", "! hello", "$data_read query=\"x\" -> R", "$ ", "$set", "$append",
            "parallel:", "try:", "catch err:", "needs: " + self.pick(TARGET_NAMES), "needs: a, b",
            "elif " + self.cond() + ":", "$llm prompt=\"x\"", "just some text", "branch X:",
        ])

    def op_line(self):
        c = self.r.random()
        if c < 0.38:
            return self.dollar_op()
        if c < 0.8:
            return self.fn_op()
        return self.misc_op()

    def scenario(self):
        v = self.pick(IDENTS)
        r = self.bind()
        tool = self.pick(TOOLS)
        conn = self.pick(CONNECTORS)
        sc = self.r.randint(0, 9)
        if sc == 0:
            return ["foreach IT in ${" + v + "}:", "    $set ACC = []", "    $append ACC ${IT}"]
        if sc == 1:
            return ['$set S = "start"', "$ " + conn + "." + tool + " q=1 -> " + r, "$append S ${" + r + self.pick(["", "|json", ".detail", "|trim"]) + "}"]
        if sc == 2:
            return ["$ " + tool + " q=\"x\" -> " + r, "emit(text=\"${" + r + "|length} items\")"] + (["$ json_parse ${" + r + "} -> P"] if self.chance(0.3) else [])
        if sc == 3:
            return ["emit(text=\"${" + r + "|json_parse}.field\")"]
        if sc == 4:
            return ['execute_skill(name="' + self.pick(["child-a", "helper", "weather-lookup", "digest"]) + '", city="x") -> ' + r,
                    "emit(text=\"${" + r + "." + self.pick(["SUMMARY", "X", "outputs", "final_vars.SUMMARY", "final_vars.Y", "field"]) + "}\")"]
        if sc == 5:
            return ["$ " + conn + " " + tool + " query=\"x\"", "$ " + conn + "." + tool + " " + self.pick(["querry", "query", "limit", "id"]) + "=1 approved=\"ok\" timeout=5"]
        if sc == 6:
            return ["$ " + tool + " q=1 -> " + r, "foreach ROW in ${" + r + "}:", "    emit(text=\"${ROW.id}\")"]
        if sc == 7:
            return ["if ${" + r + ".status} != \"ok\":", "    emit(text=\"bad\")", "elif not ${" + r + ".a.b|fallback:\"x\"}:", "    emit(text=\"meh\")"]
        if sc == 8:
            return ["$set N = 5", "$append N 1", '$set L = [{"id": 1}]', "$append L x"]
        return ['inline(skill="' + self.pick(["data-snippet", "child-a", "weekly"]) + '")', 'execute_skill(skill_name="' + self.pick(["weekly", "x", "helper"]) + '")']

    def block(self, indent, depth, n):
        lines = []
        for _ in range(n):
            c = self.r.random()
            if depth < 3 and c < 0.12:
                cond = self.cond()
                lines.append(indent + "if " + cond + self.pick([":", ":", ": ", ""]))
                lines.extend(self.block(indent + "    ", depth + 1, self.r.randint(0, 3)))
                for _ in range(self.r.randint(0, 2)):
                    lines.append(indent + "elif " + self.cond() + ":")
                    lines.extend(self.block(indent + "    ", depth + 1, self.r.randint(0, 2)))
                if self.chance(0.4):
                    lines.append(indent + "else:")
                    lines.extend(self.block(indent + "    ", depth + 1, self.r.randint(0, 2)))
            elif depth < 3 and c < 0.2:
                it = self.ident() if self.chance(0.3) else self.pick(["IT", "ITEM", "ROW", "LINE"])
                if it not in self.bound:
                    self.bound.append(it)
                lst = self.pick([self.ref(allow_filter=False), self.ref(), "[1, 2, 3]", self.ref() + ".items"])
                lines.append(indent + "foreach " + it + " in " + lst + self.pick([":", ":", ""]))
                lines.extend(self.block(indent + "    ", depth + 1, self.r.randint(0, 3)))
            elif c < 0.24:
                lines.append("")
            elif c < 0.31:
                for sl in self.scenario():
                    lines.append(indent + sl if sl else "")
            else:
                ind = indent
                if self.chance(0.04):
                    ind = indent + self.pick([" ", "  ", "\t"]) if self.chance(0.5) else indent[:-1]
                lines.append(ind + self.op_line())
        return lines

    # -- frontmatter ----------------------------------------------------------
    def frontmatter(self, name):
        lines = []
        hdr = lambda k, v: lines.append(self.pick(["# ", "#", "#  "]) + k + self.pick([": ", ":", " : "]) + v)
        hdr(self.pick(["Skill", "Skill", "skill", "SKILL"]), name)
        if self.chance(0.7):
            hdr("Description", self.words(2, 12))
        if self.chance(0.25):
            hdr("Type", self.pick(["procedural", "data", "DATA", "Procedural", "data-ish", ""]))
        if self.chance(0.5):
            hdr("Status", self.pick(["Draft", "draft", "Approved", "Approved v1:a1b2c3", "Disabled", "Draft v2:xx",
                                     "Active", "APPROVED  v3:sig  extra", "", "Disabled v1:x"]))
        if self.chance(0.25):
            hdr("Autonomous", self.pick(["true", "false", "TRUE", "yes", ""]))
        if self.chance(0.3):
            hdr(self.pick(["Timeout", "Deadline"]), self.pick([
                "30", "0", "-5", "abc", "12s", " 7", "+8", "0x1A", "1e3", "007", "1_000", "99999999999999999999",
                "123456789012345678901234567890", "9" * 400, "${T}", "$(T)", "3.9", "", " 12", "١٢",
                "5 minutes", "-0", "18446744073709551616", "9007199254740993"]))
        if self.chance(0.75):
            vs = []
            for _ in range(self.r.randint(1, 5)):
                v = self.ident() if self.chance(0.85) else self.pick(["A B", "x y=1", "HTTP"])
                if v not in self.vars:
                    self.vars.append(v.split(" ")[0])
                if self.chance(0.6):
                    dv = self.pick(['"Valdese"', "'x'", "5", '""', "https://a.b/c,https://d.e", "[1, 2]", '{"a": 1}',
                                    "a b c", "1 B=2", '"hello, world"', "x=y", "'unbalanced", '"a" "b"', "Bearer abcdefghijklmnopqrstuvwxyzABCD",
                                    "token=abc", "true", "[]", "", "${OTHER}", "'a b' C=2"])
                    v = v + self.pick(["=", " = ", "="]) + dv
                vs.append(v)
            hdr("Vars", self.pick([", ", ",", " , "]).join(vs) if self.chance(0.9) else " ".join(vs))
        if self.chance(0.25):
            rs = [self.pick(IDENTS + ENVELOPE + RESERVED + ["X=1", ""]) for _ in range(self.r.randint(1, 3))]
            hdr("Returns", ", ".join(rs) if self.chance(0.9) else "(none)")
        if self.chance(0.2):
            hdr("Tags", self.pick(["ops, Ops, monitoring", "", "(none)", "a,,b", " X , y "]))
        if self.chance(0.3):
            hdr("Triggers", self.pick(["cron: 0 9 * * *", "cron: 30,45 9 * * 1-5, event: deploy", "event: push",
                                       "session: start", "cron:", "nightly", "CRON: 1 * * * *, Event: x", "(none)",
                                       "cron: 0 9 * * *, cron: 0 17 * * *"]))
        if self.chance(0.35):
            hdr("Output", self.pick(["text", "agent: ops", "agent: alice@session", "template: digest", "file: out.md",
                                     "none", "agent", "text: x", "email: a", "agent:", "text, agent: bob", "Agent: x@session, none",
                                     "(none)"]))
        if self.chance(0.12):
            hdr("Event-type", self.pick(["alert", ""]))
        if self.chance(0.12):
            hdr("Templates", self.pick(["digest, weekly", "(none)", "a, , b", "child-a"]))
        for _ in range(self.r.randint(0, 3) if self.chance(0.4) else 0):
            hdr("Requires", self.pick([
                "user-var:city -> CITY", "user-var:city → CITY (fallback: \"Valdese\")", "system-var:tz->TZ (fallback: UTC)",
                "secret.API_KEY", "secret.GH data_store.fts", "llm.prompt skill_store.query", "secret.bad-name",
                "Foo.Bar", "user-var:x -> 9X", "(none)", "user-var:a b -> X", "secret.API_KEY secret.OTHER",
                "data_store.semantic", "local_model.run"]))
            if "CITY" not in self.vars:
                self.vars.append("CITY")
        if self.chance(0.05):
            hdr("OnError", "retry")
        if self.chance(0.05):
            lines.append("# Delivery-context: x")
        if self.chance(0.08):
            hdr(self.pick(["Author", "Version", "Notes"]), self.words())
        if self.chance(0.1):
            lines.append(self.pick(["# just a comment", "#", "## Heading", "# no colon here"]))
        return lines

    def template(self):
        lines = []
        for _ in range(self.r.randint(1, 5)):
            c = self.r.random()
            if c < 0.4:
                lines.append(self.words(2, 10) + (" " + self.ref() if self.chance(0.5) else ""))
            elif c < 0.55:
                lines.append(self.pick(["Summary:", "Notes:", "Result: " + self.ref(), "Weather:"]))
            elif c < 0.65:
                lines.append("")
            elif c < 0.7:
                lines.append("    indented template prose " + self.ref())
            elif c < 0.75:
                lines.append("Token: {{secret.API_KEY}}")
            else:
                lines.append(self.words(1, 5))
        return lines

    def skill(self):
        name = self.pick(["weather-brief", "morning-sweep", "default", "child-a", "helper", "x", "Report Gen", "if",
                          "data-snippet", "notify-ops", ""])
        lines = self.frontmatter(name)
        if self.chance(0.3):
            lines.append("")
            lines.extend(self.template())
        lines.append("")
        tnames = []
        for _ in range(self.r.randint(0, 4) if self.chance(0.92) else 0):
            tn = self.pick(TARGET_NAMES) if self.chance(0.93) else self.pick(RESERVED + ["9bad", "has space"])
            tnames.append(tn)
        for idx, tn in enumerate(tnames):
            deps = []
            if self.chance(0.4) and tnames:
                deps = [self.pick(tnames + ["missing_dep"]) for _ in range(self.r.randint(1, 2))]
            head = tn + ":"
            if deps:
                head += self.pick([" ", " needs: ", " ", "  "]) + self.pick([" ", ", ", ","]).join(deps)
            lines.append(head)
            lines.extend(self.block("    ", 0, self.r.randint(0, 6)))
            if self.chance(0.15):
                lines.append("else:")
                lines.extend(self.block("    ", 0, self.r.randint(1, 3)))
            if self.chance(0.3):
                lines.append("")
        if self.chance(0.08):
            lines.append("    orphan op line")
        if tnames and self.chance(0.75):
            lines.append("default: " + (self.pick(tnames) if self.chance(0.9) else self.pick(["missing", ""])))
        elif self.chance(0.1):
            lines.append("default:")
        if self.chance(0.12):
            lines.append("")
            lines.extend(self.template())
        if self.chance(0.06):
            lines.append(self.pick(["if ${X}:", "else:", "elif ${X}:"]))
        return "\n".join(lines) + self.pick(["\n", "\n", "", "\n\n"])


# ---------------------------------------------------------------------------
# options
# ---------------------------------------------------------------------------

def gen_options(g, src):
    r = g.r
    o = {}
    if g.chance(0.3):
        o["callSite"] = g.pick(["cli", "api", "compile-preflight"])
    if g.chance(0.3):
        o["enableUnsafeShell"] = g.chance(0.5)
    if g.chance(0.55):
        o["mcpConnectorNames"] = r.sample(CONNECTORS, r.randint(0, 4))
    if g.chance(0.25):
        o["mcpConnectorAllowedTools"] = {c: r.sample(TOOLS, r.randint(0, 3)) for c in r.sample(CONNECTORS, r.randint(1, 3))}
    if g.chance(0.25):
        schemas = {}
        for c in r.sample(CONNECTORS, r.randint(1, 3)):
            tools = {}
            for t in r.sample(TOOLS, r.randint(1, 3)):
                props = {k: {"type": "string"} for k in r.sample(["query", "limit", "prompt", "content", "mode", "id"], r.randint(0, 3))}
                schema = {"type": "object", "properties": props}
                if g.chance(0.5):
                    schema["required"] = r.sample(["query", "limit", "id", "content"], r.randint(0, 2))
                if g.chance(0.15):
                    schema["additionalProperties"] = True
                if g.chance(0.08):
                    schema = {"type": "object"}
                tools[t] = {"inputSchema": schema}
            schemas[c] = tools
        o["mcpConnectorToolSchemas"] = schemas
    if g.chance(0.1):
        o["connectorConfigErrors"] = [g.pick(["connectors.json: unknown connector class 'Foo' for 'x'",
                                              "connectors.json: missing field", "unknown connector class Bar"])]
    if g.chance(0.3):
        o["agentConnectorNames"] = r.sample(["slack", "email", "ops"], r.randint(0, 2))
    if g.chance(0.3):
        o["localModelAliases"] = r.sample(["qwen", "default", "llama3", "gpt-x"], r.randint(0, 3))
        if g.chance(0.5):
            o["localModelsAvailable"] = r.sample(["qwen2.5:7b", "llama3:8b", "mistral"], r.randint(0, 2))
    elif g.chance(0.05):
        o["localModelsAvailable"] = ["orphan-model"]
    if g.chance(0.15):
        o["bareArrayReturnTools"] = r.sample(TOOLS, r.randint(1, 3))
    if g.chance(0.35):
        o["shellAllowlist"] = r.sample(["echo", "curl", "cat", "ls", "bash", "jq", "date", "grep"], r.randint(0, 4))
    if g.chance(0.2):
        o["capabilities"] = [
            {"connector_type": "skill_store", "features": {"query": True, "versions": False}},
            {"connector_type": "data_store", "features": {"fts": True, "semantic": g.chance(0.5)}},
            {"connector_type": "local_model", "features": {"run": True}},
        ][:r.randint(0, 3)]
    if g.chance(0.3):
        skills = []
        for nm in r.sample(["child-a", "helper", "weather-lookup", "digest", "data-snippet", "weekly", "x", "weather-brief"], r.randint(0, 5)):
            ret = g.pick(["", "# Returns: SUMMARY, X\n", "# Returns: field\n", "# Returns: (none)\n", "# Returns: a, a, b\n"])
            skills.append({"name": nm, "status": g.pick(["Draft", "Approved", "Disabled"]),
                           "source": "# Skill: " + nm + "\n" + ret + "run:\n    emit(text=\"hi\")\ndefault: run\n"})
        if g.chance(0.2):
            skills.append({"name": "x", "status": "Draft", "source": src})
            skills.append({"name": "x", "status": "Draft", "source": "# Skill: x\n"})
        st = {"skills": skills}
        if g.chance(0.1):
            st["error"] = g.pick(["ECONNREFUSED 127.0.0.1:5432", "store offline"])
        o["skillStore"] = st
    return o


# ---------------------------------------------------------------------------
# mutations
# ---------------------------------------------------------------------------

def mutate(g, text):
    r = g.r
    lines = text.split("\n")
    for _ in range(r.randint(1, 3)):
        m = r.random()
        if not lines:
            break
        i = r.randrange(len(lines))
        if m < 0.12:
            del lines[i]
        elif m < 0.22:
            lines.insert(i, lines[i])
        elif m < 0.34:
            lines[i] = " " * r.randint(1, 5) + lines[i]
        elif m < 0.42:
            lines[i] = lines[i].lstrip(" ")
        elif m < 0.48:
            lines[i] = "\t" + lines[i]
        elif m < 0.58:
            k = r.randint(0, len(lines[i]))
            lines[i] = lines[i][:k] + g.pick(UNI_WS) + lines[i][k:]
        elif m < 0.64:
            lines[i] = lines[i] + g.pick(UNI_WS + [" ", "\t", "\r"])
        elif m < 0.72:
            k = r.randint(0, len(lines[i]))
            lines[i] = lines[i][:k] + g.pick(ASTRAL + ["é", "\"", "'", "\"\"\"", "(", ")", "{", "}", "$", "|", ":", "=", ",", "#"]) + lines[i][k:]
        elif m < 0.8:
            j = r.randrange(len(lines))
            lines[i], lines[j] = lines[j], lines[i]
        elif m < 0.86:
            lines[i] = lines[i].replace("${", "$(", 1).replace("}", ")", 1)
        else:
            lines[i] = lines[i][: r.randint(0, len(lines[i]))]
    out = "\n".join(lines)
    if g.chance(0.15):
        out = out.replace("\n", "\r\n")
    if g.chance(0.06):
        out = "﻿" + out
    return out


def wrap_markdown(g, text):
    fence = g.pick(["```skillscript", "```skill", "```skill  ", "```Skill", "``` skillscript", "```skillscript\r"])
    pre = g.pick(["# My skill\n\nSome prose about it.\n\n", "", "Intro with ```inline``` code.\n", "Text\n```js\nconsole.log(1)\n```\n"])
    post = g.pick(["\n", "\nMore prose.\n```skill\n# Skill: second\n```\n", "", "\n```  \n"])
    close = g.pick(["```", "```", "``` ", "````"])
    return pre + fence + "\n" + text.rstrip("\n") + "\n" + close + post


# ---------------------------------------------------------------------------
# micro cases
# ---------------------------------------------------------------------------

def micro_cases(g):
    out = []
    nums = ["1", "+9", "08", "12abc", "0", "00", "-1", "-0", "1e21", "1000000000000000000000", "123456789012345678901",
            "4294967296", "9007199254740993", "9" * 25, "9" * 330, " 42", "4 2", "١٢", "1_0", "0.5", ".5", "5.",
            "0b11", "0x10", "Infinity", "NaN", "\t3", "3 ", "${N}x", "$(N)", "$N"]
    for i, n in enumerate(nums):
        out.append(("micro_num_%02d" % i, "# Skill: n\n# Timeout: %s\n# Deadline: %s\nrun:\n    emit(text=\"x\")\ndefault: run\n" % (n, nums[(i * 7) % len(nums)]), None))
    argvs = ['["a"', '["a",', '["a" "b"]', '[a]', '["a\\x"]', '["\\u12"]', '["\t"]', '[-]', '[1e]', '[01]', '["a"]]',
             '[tru]', '[nulx]', '["aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" x]', '["aaaaaaaaaaaaaa", x, "bbbbbbbbbbbbbbbbbbbbbbbbbbb"]',
             '[1.]', '[.5]', '["😀😀😀😀😀😀😀😀😀😀😀😀😀😀" x]', '["😀", "😀😀😀😀😀😀😀😀😀😀", x]', '{"a":1,}', '{a:1}',
             '["\\\\Ā"]', '[1,2,3,4,5,6,7,8,9,10,11,x]', '["x"]  y', '[]', '[1]', '["ok"]', '["a", ["b"]]', '[null]',
             '["\\ud800"]', '["\\ud83d\\ude00", "x"]', 'Infinity', '[object Object]']
    for i, a in enumerate(argvs):
        q = g.pick(["", "'"])
        val = q + a + q if q and "'" not in a else a
        out.append(("micro_argv_%02d" % i, "# Skill: a\nrun:\n    shell(argv=%s) -> R\n    notify(agent=\"x\", connectors=%s)\ndefault: run\n" % (val, a), None))
    # collation: several targets with names that sort differently under ICU vs code points
    names = ["Zeta", "alpha", "_x", "a-b", "a_b", "a0", "ab", "B", "b", "aB", "Ab", "x1", "X1", "__z", "z-", "z_"]
    for k in range(10):
        sel = g.r.sample(names, g.r.randint(3, 8))
        body = "# Skill: c\n"
        for nm in sel:
            body += nm + ":\n    $ undeclared_tool x=${MISSING_" + str(k) + "}\n    $append ACC_" + nm.replace("-", "_") + " x\n"
        body += "default: " + sel[0] + "\n"
        out.append(("micro_sort_%02d" % k, body, {"mcpConnectorNames": ["web"]} if k % 2 else None))
    # UTF-16 truncation boundaries
    for k in range(12):
        pad = "a" * (36 + k)
        emo = g.pick(ASTRAL)
        body = ("# Skill: u\n# Vars: X=\"Bearer abcdefghijklmnopqrstuvwxyzABCDEF%s\"\nrun:\n    $set %s%s more\n"
                "    shell(command=\"%s%s tail\", unsafe=true)\n    $ tool %s%s:x y\n    $set Q = 1\n    $append Q 2\n"
                "    $set N = %s\n    $append N x\ndefault: run\n") % (pad[:20] + emo, "9" + pad[:k], emo, pad, emo, pad[:30], emo,
                                                                   "{" + pad + emo + "}")
        out.append(("micro_u16_%02d" % k, body, {"enableUnsafeShell": False}))
    return out


# ---------------------------------------------------------------------------

def main():
    args = sys.argv[1:]
    out_dir = args[0]
    seed = 20261012
    count = 520
    upstream = []
    i = 1
    while i < len(args):
        if args[i] == "--seed":
            seed = int(args[i + 1]); i += 2
        elif args[i] == "--count":
            count = int(args[i + 1]); i += 2
        elif args[i] == "--upstream":
            upstream.append(args[i + 1]); i += 2
        else:
            raise SystemExit("bad arg " + args[i])
    rng = random.Random(seed)
    os.makedirs(out_dir, exist_ok=True)
    up_texts = []
    for d in upstream:
        for f in sorted(os.listdir(d)):
            with open(os.path.join(d, f), encoding="utf-8") as fh:
                up_texts.append(fh.read())
    cases = []
    for k in range(count):
        g = G(rng)
        kind = rng.random()
        if kind < 0.62 or not up_texts:
            text = g.skill()
            name = "gen_%04d" % k
            if g.chance(0.25):
                text = mutate(g, text)
                name = "genmut_%04d" % k
        else:
            text = mutate(g, rng.choice(up_texts))
            name = "upmut_%04d" % k
        ext = ".skill"
        if g.chance(0.08):
            text = wrap_markdown(g, text)
            ext = ".skill.md"
        opts = gen_options(g, text) if g.chance(0.5) else None
        cases.append((name, ext, text, opts))
    for name, text, opts in micro_cases(G(rng)):
        cases.append((name, ".skill", text, opts))
    for name, ext, text, opts in cases:
        with open(os.path.join(out_dir, name + ext), "w", encoding="utf-8", newline="") as fh:
            fh.write(text)
        if opts is not None:
            with open(os.path.join(out_dir, name + ".options.json"), "w", encoding="utf-8") as fh:
                json.dump(opts, fh, indent=1, ensure_ascii=False)
    print("wrote", len(cases), "cases to", out_dir)


if __name__ == "__main__":
    main()
