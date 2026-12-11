#!/usr/bin/env python3
"""Generate the hidden parity corpus (tests/corpus/*.py + cases.txt).

    python3 tests/gen_corpus.py [OUTDIR]                       # write the scenarios
    REF_LIB=<dir holding the reference rich package> python3 tests/gen_corpus.py [OUTDIR]
                                                               # ... and drop scenarios on which the
                                                               # reference crashes at import or is not
                                                               # deterministic (3 runs each)

Every scenario is a small standalone program that builds consoles with fixed width / colour system /
environment and prints observations to stdout (see corpus_support/_h.py). The seed is fixed, so the
corpus is reproducible. The scenario ids carry the area: tree.*, json.*, pretty.*, table.*, cast.*,
env.*, cells.*, text.*, log.*, pad.*, mix.*, export.*, regress.*.
"""
import os
import random
import shutil
import subprocess
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
OUT = Path(sys.argv[1]) if len(sys.argv) > 1 else HERE / "corpus"

HEADER = """from _h import *
from rich.text import Text
from rich.tree import Tree
from rich.panel import Panel
from rich.table import Table, Column
from rich.pretty import Pretty, pretty_repr, pprint
from rich.json import JSON
from rich.columns import Columns
from rich.padding import Padding
from rich.align import Align
from rich.rule import Rule
from rich.segment import Segment
from rich.console import Group
from rich.measure import Measurement
from rich import box
"""

SCENARIOS = {}  # id -> source


def add(sid, body):
    assert sid not in SCENARIOS, sid
    SCENARIOS[sid] = HEADER + body


def kw(d):
    return "".join(", %s=%r" % (k, v) for k, v in d.items())


def pick_console(rng, widths=(16, 20, 24, 30, 40, 60, 80), record=False, height=None):
    width = rng.choice(widths)
    color = rng.choice(["truecolor", "truecolor", "standard", "256", None])
    extra = ""
    if rng.random() < 0.15:
        extra += ", encoding='ascii'"
    if rng.random() < 0.1:
        extra += ", legacy_windows=True"
    if record:
        extra += ", record=True"
    if height:
        extra += ", height=%d" % height
    return "c = mk(width=%d, color=%r%s)\n" % (width, color, extra)


# =================================================================================================
# tree.*
# =================================================================================================

TREE_LABELS = [
    '"root"', '"alpha"', '"beta gamma"', '"[b]bold[/b] and [i]italic[/i]"', '"[red]red[/red] [u]under[/u]"',
    '"\u65e5\u672c\u8a9e\u306e\u30e9\u30d9\u30eb"', '"\U0001f600 emoji label"', '"two\\nlines"', '"a\\nb\\nc"',
    '"a long label that is meant to wrap when the available width gets small enough"',
    '"https://example.com/a/b 3.14 True None"', 'Text("styled", style="magenta")',
    'Text.from_markup("[b]x[/b] y [green]z[/green]")', 'Panel("boxed", expand=False)', 'Pretty({"a": [1, 2]})',
    '":file_folder: folder"', '"tab\\tchar"', '"\u00e9\u0301 combining"', '"x" * 30',
    'JSON(\'{"k": [1, 2]}\')',
]
STYLES = ["bold", "italic cyan", "on red", "dim", "underline", "green", "reverse", "bold yellow on blue"]
GUIDES = ["bold red", "uu green", "underline", "dim", "bold", "on yellow", "blue", "italic magenta", "bold on white"]


def gen_tree(rng, sid, mode=None):
    lines = []
    counter = [0]
    maxd = rng.choice([2, 3, 3, 4])

    def label():
        return rng.choice(TREE_LABELS)

    def node_kw():
        d = {}
        if rng.random() < 0.3:
            d["style"] = rng.choice(STYLES)
        if rng.random() < 0.4:
            d["guide_style"] = rng.choice(GUIDES)
        if rng.random() < 0.12:
            d["expanded"] = False
        if rng.random() < 0.2:
            d["highlight"] = True
        return d

    def build(parent, depth):
        n = rng.choice([0, 1, 1, 2, 2, 3, 4]) if depth < maxd else 0
        for _ in range(n):
            counter[0] += 1
            v = "n%d" % counter[0]
            lines.append("%s = %s.add(%s%s)" % (v, parent, label(), kw(node_kw())))
            build(v, depth + 1)

    rootkw = node_kw()
    hide = rng.choice([None, None, True, True, True, False])
    via_attr = hide is True and rng.random() < 0.15
    if hide is not None and not via_attr:
        rootkw["hide_root"] = hide
    # root must get at least one child most of the time
    first = ["t = Tree(%s%s)" % (label(), kw(rootkw))]
    build("t", 0)
    if not counter[0] and rng.random() < 0.8:
        lines.append("t.add(%s)" % label())
        lines.append("t.add(%s%s)" % (label(), kw(node_kw())))
    body = pick_console(rng, record=rng.random() < 0.25)
    body += "def scn():\n"
    body += "".join("    %s\n" % l for l in first + lines)
    if via_attr:
        body += "    t.hide_root = True\n"
    mode = mode or rng.choice(["plain", "plain", "plain", "panel", "table", "group", "measure", "columns"])
    if mode == "plain":
        body += "    c.print(t)\n"
    elif mode == "panel":
        body += "    c.print(Panel(t, title='tree'))\n"
    elif mode == "table":
        body += "    tb = Table('k', 'tree'); tb.add_row('row', t); tb.add_row('x', 'y')\n    c.print(tb)\n"
    elif mode == "group":
        body += "    c.print(Group('before', t, 'after'))\n"
    elif mode == "columns":
        body += "    c.print(Columns([t, 'beta', t]))\n"
    else:
        body += "    c.print(t)\n    m = Measurement.get(c, c.options, t)\n    emit('measure', tuple(m))\n"
    body += "run('main', scn)\nflush(c, 'main')\n"
    if "record=True" in body:
        body += "exported(c, 'rec')\n"
    add(sid, body)


# =================================================================================================
# json.*
# =================================================================================================

JSON_TEXTS = [
    '{"a": 1, "b": [1, 2, 3], "c": {"d": null, "e": true}}',
    '[1, 2.5, "x", null, true, {"k": []}, {}]',
    '{"unicode": "\u65e5\u672c\u8a9e \u00e9 \U0001f600", "esc": "line\\nbreak \\"quoted\\""}',
    '{"b": 2, "a": 1, "C": 3, "1": {"z": 1, "y": 2}}',
    '{"long": "' + "x" * 70 + '", "n": [1,2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20]}',
    '{"nested": {"l1": {"l2": {"l3": {"l4": [1, [2, [3, [4]]]]}}}}}',
    '{"nan": NaN, "inf": Infinity, "ninf": -Infinity}',
    '"just a string"', "42", "[]", "{}", 'null',
    '{"k": "http://example.com/x?y=1", "ip": "10.0.0.1", "t": true, "f": false, "n": null}',
]
JSON_DATA = [
    '{"a": 1, "b": [1, 2, 3], "c": {"d": None, "e": True}}',
    '{"b": 2, "a": 1, "C": 3, "1": {"z": 1, "y": 2}}',
    '{"unicode": "\u65e5\u672c\u8a9e \u00e9 \U0001f600", "e": "\\u00e9"}',
    '{1: "int", 2.5: "float", True: "bool", None: "none", "s": "str"}',
    '{(1, 2): "tuple key", "ok": 1}',
    '{"obj": Thing(), "ok": 1}',
    '{"nan": float("nan"), "inf": float("inf"), "ninf": -float("inf")}',
    '[Thing(), (1, 2), {"x": Thing()}, "end"]',
    '{"s": {1, 2, 3}, "d": {"k": [1, 2]}}',
    '{"deep": {"a": {"b": {"c": {"d": {"e": [1, [2, [3]]]}}}}}, "list": list(range(30))}',
    '[{"id": i, "name": "item %d" % i, "tags": ["a", "b"][:i % 3]} for i in range(6)]',
    '"scalar \u00e9"',
    '{"cycle": CYC}',
]
INDENTS = [None, None, 0, 1, 2, 2, 2, 3, 4, 7, "\t", "  ", "--", "", " ", "\u2192 ", "\u2502  "]
DEFAULTS = [None, None, None, "dflt_repr", "dflt_name", "dflt_fail"]


def gen_json(rng, sid, kind=None):
    kind = kind or rng.choice(["text", "text", "data", "data", "obj", "obj_panel", "module", "err"])
    indent = rng.choice(INDENTS)
    body = pick_console(rng, widths=(10, 16, 24, 40, 80), record=rng.random() < 0.1)
    body += "CYC = []\nCYC.append(CYC)\n"
    opts = {}
    if indent != 2 or rng.random() < 0.2:
        opts["indent"] = indent
    if rng.random() < 0.3:
        opts["highlight"] = rng.choice([True, False])
    if kind in ("data", "obj", "obj_panel", "module", "err"):
        if rng.random() < 0.35:
            opts["sort_keys"] = True
        if rng.random() < 0.3:
            opts["ensure_ascii"] = rng.choice([True, False])
        if rng.random() < 0.3:
            opts["skip_keys"] = True
        if rng.random() < 0.2:
            opts["allow_nan"] = False
        if rng.random() < 0.15:
            opts["check_circular"] = False
        d = rng.choice(DEFAULTS)
        if d:
            opts["default"] = d
    optstr = ""
    for k, v in opts.items():
        optstr += ", %s=%s" % (k, v if k == "default" else repr(v))
    if kind == "text":
        t = rng.choice(JSON_TEXTS)
        body += "def scn():\n    c.print_json(%r%s)\n" % (t, optstr)
    elif kind == "data":
        d = rng.choice(JSON_DATA)
        body += "def scn():\n    c.print_json(data=%s%s)\n" % (d, optstr)
    elif kind == "obj":
        d = rng.choice(JSON_DATA)
        body += "def scn():\n    c.print(JSON.from_data(%s%s))\n" % (d, optstr)
    elif kind == "obj_panel":
        t = rng.choice(JSON_TEXTS[:6])
        opts2 = {k: v for k, v in opts.items() if k in ("indent", "highlight")}
        s2 = "".join(", %s=%r" % (k, v) for k, v in opts2.items())
        body += "def scn():\n    c.print(Panel(JSON(%r%s)))\n    tb = Table('j'); tb.add_row(JSON(%r%s)); c.print(tb)\n" % (t, s2, t, s2)
    elif kind == "module":
        d = rng.choice(JSON_DATA)
        body += "import rich\nrich._console = c\ndef scn():\n    rich.print_json(data=%s%s)\n" % (d, optstr)
    else:  # err
        which = rng.choice(["badjson", "nonstr", "both", "circ"])
        if which == "badjson":
            body += "def scn():\n    c.print_json('{\"a\": }'%s)\n" % optstr
        elif which == "nonstr":
            body += "def scn():\n    c.print_json([1, 2]%s)\n" % optstr
        elif which == "both":
            body += "def scn():\n    c.print_json('[1]', data=[2]%s)\n" % optstr
        else:
            body += "def scn():\n    c.print_json(data=CYC%s)\n" % optstr
    body += "run('main', scn)\nflush(c, 'main')\n"
    if "record=True" in body:
        body += "exported(c, 'rec')\n"
    add(sid, body)


# =================================================================================================
# pretty.*
# =================================================================================================


def gen_obj(rng, depth):
    if depth <= 0 or rng.random() < 0.18:
        return rng.choice([
            "1", "2.5", "'text'", "'a longer string value that is not so short'", "None", "True", "b'bytes'",
            "Plain()", "range(5)", "1+2j", "'\u65e5\u672c'", "[]", "{}", "()", "set()",
        ])
    n = rng.choice([1, 2, 3, 3, 4])
    kind = rng.choice(["list", "tuple", "dict", "dict", "dc", "attr", "rr", "ang", "auto", "nt", "deque",
                       "counter", "defaultdict", "set", "ordered", "list", "dict"])
    kids = [gen_obj(rng, depth - 1) for _ in range(n)]
    if kind == "list":
        return "[%s]" % ", ".join(kids)
    if kind == "tuple":
        return "(%s,)" % ", ".join(kids)
    if kind == "dict":
        return "{%s}" % ", ".join("'k%d': %s" % (i, k) for i, k in enumerate(kids))
    if kind == "ordered":
        return "OrderedDict([%s])" % ", ".join("('o%d', %s)" % (i, k) for i, k in enumerate(kids))
    if kind == "dc":
        return "DC(a=%s, b=%s, c=[%s])" % (kids[0], kids[-1], ", ".join(kids[1:-1]))
    if kind == "attr":
        return "AT(x=%s, y=%s)" % (kids[0], kids[-1])
    if kind == "rr":
        return "RR(%s, key=%s)" % (kids[0], kids[-1])
    if kind == "ang":
        return "Ang(%s, name=%s)" % (kids[0], kids[-1])
    if kind == "auto":
        return "Auto(%s, b=%s)" % (kids[0], kids[-1])
    if kind == "nt":
        return "NT(%s, %s)" % (kids[0], kids[-1])
    if kind == "deque":
        return "deque([%s])" % ", ".join(kids)
    if kind == "counter":
        return "Counter({%s})" % ", ".join("'c%d': %d" % (i, i + 1) for i in range(n))
    if kind == "defaultdict":
        return "defaultdict(list, {%s})" % ", ".join("'d%d': %s" % (i, k) for i, k in enumerate(kids))
    return "{%s}" % ", ".join(str(i) for i in range(n))


def gen_pretty(rng, sid, kind=None):
    obj = gen_obj(rng, rng.choice([3, 4, 5, 6]))
    kind = kind or rng.choice(["repr", "repr", "obj", "obj", "pprint", "panel"])
    depth = rng.choice([None, 0, 1, 2, 2, 3, 4])
    opts = {}
    if depth is not None or rng.random() < 0.1:
        opts["max_depth"] = depth
    if rng.random() < 0.25:
        opts["expand_all"] = True
    if rng.random() < 0.25:
        opts["max_length"] = rng.choice([1, 2, 3])
    if rng.random() < 0.2:
        opts["max_string"] = rng.choice([3, 8])
    body = pick_console(rng, widths=(20, 30, 40, 60, 100), record=rng.random() < 0.1)
    body += "obj = %s\n" % obj
    if kind == "repr":
        o = dict(opts)
        o["max_width"] = rng.choice([20, 30, 40, 60, 80])
        if rng.random() < 0.2:
            o["indent_size"] = rng.choice([1, 2, 8])
        body += "def scn():\n    emit('pretty_repr', pretty_repr(obj%s))\n" % kw(o)
    elif kind == "obj":
        o = dict(opts)
        if rng.random() < 0.3:
            o["indent_guides"] = True
        body += "def scn():\n    c.print(Pretty(obj%s))\n" % kw(o)
    elif kind == "pprint":
        o = dict(opts)
        o["console"] = None
        o.pop("console")
        body += "def scn():\n    pprint(obj, console=c%s)\n" % kw(o)
    else:
        o = dict(opts)
        body += "def scn():\n    c.print(Panel(Pretty(obj%s), title='p'))\n    tb = Table('a', 'b'); tb.add_row(Pretty(obj%s), 'x'); c.print(tb)\n" % (kw(o), kw(o))
    body += "run('main', scn)\nflush(c, 'main')\n"
    if "record=True" in body:
        body += "exported(c, 'rec')\n"
    add(sid, body)


# =================================================================================================
# table.*
# =================================================================================================

CELLS = [
    '"one"', '"two\\nlines"', '"three\\nlines\\nhere"', '"a\\nb\\nc\\nd\\ne"', 'Text("styled\\nmulti", style="bold green")',
    'Panel("boxed", expand=False)', '"\u65e5\u672c\u8a9e\\n\u30c6\u30b9\u30c8"', '"[b]markup[/b]\\n[i]x[/i]"', '"long text that has to wrap inside a narrow column"',
    'Pretty([1, 2, 3])', 'Tree("t").add("leaf") and Tree("tree", hide_root=False)', '""', '"\U0001f600"', '"x"',
]
BOXES = [None, "box.SQUARE", "box.ROUNDED", "box.ASCII", "box.MINIMAL", "box.HEAVY_HEAD", "box.SIMPLE", "box.DOUBLE"]


def gen_table(rng, sid):
    ncols = rng.choice([1, 2, 2, 3, 3, 4])
    cols = []
    for i in range(ncols):
        d = {}
        v = rng.choice([None, None, "top", "middle", "bottom", "middle", "bottom", "top"])
        if v:
            d["vertical"] = v
        if rng.random() < 0.3:
            d["justify"] = rng.choice(["left", "center", "right"])
        if rng.random() < 0.2:
            d["style"] = rng.choice(["red", "on blue", "bold", "dim green"])
        if rng.random() < 0.15:
            d["no_wrap"] = True
        if rng.random() < 0.15:
            d["header_style"] = rng.choice(["bold magenta", "italic", "on yellow"])
        if rng.random() < 0.15:
            d["min_width"] = rng.choice([6, 10])
        hdr = "col%d" % i + rng.choice(["", "", "\nsecond", "\nsecond\nthird"])
        cols.append("tb.add_column(%r%s)" % (hdr, kw(d)))
    topts = {}
    if rng.random() < 0.7:
        b = rng.choice(BOXES)
        if b:
            topts["box"] = "@" + b
    if rng.random() < 0.3:
        topts["show_lines"] = True
    if rng.random() < 0.3:
        topts["row_styles"] = rng.choice([["dim", ""], ["on grey11", "on grey23"], ["bold", "none"]])
    if rng.random() < 0.15:
        topts["leading"] = 1
    if rng.random() < 0.2:
        topts["padding"] = rng.choice([(0, 0), (1, 2), (0, 3)])
    if rng.random() < 0.2:
        topts["show_footer"] = True
    if rng.random() < 0.15:
        topts["show_header"] = False
    if rng.random() < 0.2:
        topts["expand"] = True
    if rng.random() < 0.15:
        topts["title"] = "Table title"
    if rng.random() < 0.15:
        topts["caption"] = "caption text"
    if rng.random() < 0.15:
        topts["style"] = "on #202020"
    if rng.random() < 0.1:
        topts["pad_edge"] = False
    if rng.random() < 0.1:
        topts["collapse_padding"] = True
    t_src = ", ".join("%s=%s" % (k, v[1:] if isinstance(v, str) and v.startswith("@") else repr(v)) for k, v in topts.items())
    rows = []
    for r in range(rng.choice([1, 2, 3, 4])):
        cells = ", ".join(rng.choice(CELLS) for _ in range(ncols))
        ro = {}
        if rng.random() < 0.15:
            ro["style"] = rng.choice(["on red", "bold", "underline"])
        if rng.random() < 0.1:
            ro["end_section"] = True
        rows.append("tb.add_row(%s%s)" % (cells, kw(ro)))
    body = pick_console(rng, widths=(24, 30, 40, 60, 80, 100), record=rng.random() < 0.15)
    body += "def scn():\n    tb = Table(%s)\n" % t_src
    body += "".join("    %s\n" % l for l in cols + rows)
    if topts.get("show_footer"):
        feet = [rng.choice(["f", "f\ng", "f\ng\nh"]) for _ in range(ncols)]
        body += "    for col, f in zip(tb.columns, %r):\n        col.footer = f\n" % feet
    body += "    c.print(tb)\n"
    body += "run('main', scn)\nflush(c, 'main')\n"
    if "record=True" in body:
        body += "exported(c, 'rec')\n"
    add(sid, body)


# =================================================================================================
# cast.*  (__rich__ chains, Text among print() arguments, measurement of cast objects)
# =================================================================================================

CAST_OBJS = ["RStr()", "RText()", "RPanel()", "RTail()", "RMid()", "RHead()", "RHeadStr()", "RLong3()", "Same(0)", "Same(1)",
             "Same(3)", "Ping()", "Pong()", "Anything()"]
TEXT_ARGS = ['Text("alpha", style="red")', '"plain [b]markup[/b]"', 'Text("beta gamma delta epsilon zeta", style="underline")',
             'Text.from_markup("[green]g[/green] t")', '"12 3.4 http://x.y True"', 'Text("end", justify="right")', '"\u65e5\u672c\u8a9e"']


def gen_cast(rng, sid):
    kind = rng.choice(["print", "print", "text", "text", "measure", "panel", "table", "render", "group"])
    body = pick_console(rng, widths=(20, 30, 40, 60))
    if kind == "print":
        objs = ", ".join(rng.choice(CAST_OBJS) for _ in range(rng.choice([1, 1, 2, 3])))
        o = {}
        if rng.random() < 0.3:
            o["justify"] = rng.choice(["left", "center", "right"])
        if rng.random() < 0.2:
            o["style"] = "on blue"
        if rng.random() < 0.2:
            o["highlight"] = False
        if rng.random() < 0.2:
            o["sep"] = " | "
        body += "def scn():\n    c.print(%s%s)\n" % (objs, kw(o))
    elif kind == "text":
        args = ", ".join(rng.choice(TEXT_ARGS) for _ in range(rng.choice([1, 2, 3, 4])))
        o = {}
        if rng.random() < 0.5:
            o["justify"] = rng.choice(["left", "center", "right", "full"])
        if rng.random() < 0.3:
            o["overflow"] = rng.choice(["fold", "crop", "ellipsis"])
        if rng.random() < 0.2:
            o["no_wrap"] = True
        if rng.random() < 0.3:
            o["sep"] = rng.choice(["", " - ", "\\n"])
        if rng.random() < 0.3:
            o["end"] = rng.choice(["", "!\\n", "\\n\\n"])
        if rng.random() < 0.3:
            o["style"] = rng.choice(["bold", "on red", "italic green"])
        if rng.random() < 0.3:
            o["highlight"] = rng.choice([True, False])
        if rng.random() < 0.2:
            o["markup"] = False
        if rng.random() < 0.15:
            o["emoji"] = False
        o_src = "".join(", %s=%s" % (k, v if k in ("sep", "end") and False else (("'%s'" % v) if k in ("sep", "end") else repr(v))) for k, v in o.items())
        body += "def scn():\n    c.print(%s%s)\n" % (args, o_src)
    elif kind == "measure":
        objs = ", ".join(rng.choice(CAST_OBJS) for _ in range(rng.choice([1, 2])))
        body += "def scn():\n    for o in (%s,):\n        emit('measure', tuple(Measurement.get(c, c.options, o)))\n" % objs
    elif kind == "panel":
        body += "def scn():\n    c.print(Panel(%s, title='p'))\n" % rng.choice(CAST_OBJS)
    elif kind == "table":
        body += "def scn():\n    tb = Table('a', 'b'); tb.add_row(%s, %s); tb.add_row(%s, 'x'); c.print(tb)\n" % (
            rng.choice(CAST_OBJS), rng.choice(CAST_OBJS), rng.choice(CAST_OBJS))
    elif kind == "render":
        body += "def scn():\n    for o in (%s,):\n        segs = list(c.render(o))\n        emit('render', [(s.text, str(s.style)) for s in segs])\n" % rng.choice(CAST_OBJS)
    else:
        body += "def scn():\n    c.print(Group(%s, %s))\n" % (rng.choice(CAST_OBJS), rng.choice(CAST_OBJS))
    body += "run('main', scn)\nflush(c, 'main')\n"
    add(sid, body)


# =================================================================================================
# env.*  (console size and colour detection from an explicit environment)
# =================================================================================================


def gen_env(rng, sid):
    env = {}
    if rng.random() < 0.7:
        env["COLUMNS"] = rng.choice(["50", "24", "120", "7", "0", "abc", " 40", "-5", "33", "65"])
    if rng.random() < 0.5:
        env["LINES"] = rng.choice(["10", "40", "0", "x", "7"])
    if rng.random() < 0.8:
        env["TERM"] = rng.choice(["xterm-256color", "xterm", "linux-16color", "foo-bar-256color", "screen-256color-bce",
                                   "ansi", "dumb", "UNKNOWN", "xterm-direct", "rxvt-unicode-256color", "vt100", "x-y-z-8color", "-256color", "xterm-color"])
    if rng.random() < 0.3:
        env["COLORTERM"] = rng.choice(["truecolor", "24bit", "yes", ""])
    if rng.random() < 0.1:
        env["NO_COLOR"] = "1"
    opts = {}
    lw = rng.choice([True, False, None])
    if lw is not None:
        opts["legacy_windows"] = lw
    if rng.random() < 0.3:
        opts["width"] = rng.choice([30, 45, 80])
    if rng.random() < 0.25:
        opts["height"] = rng.choice([12, 30])
    if rng.random() < 0.6:
        opts["color_system"] = "auto"
    opts["force_terminal"] = rng.choice([True, True, False])
    body = "def scn():\n"
    body += "    c = Console(file=Buf(), _environ=%r%s)\n" % (env, kw(opts))
    body += "    emit('size', tuple(c.size))\n    emit('width', (c.width, c.height))\n    emit('colour', (c.color_system, c.is_terminal, c.is_dumb_terminal, c.no_color))\n"
    body += "    emit('options', (c.options.max_width, c.options.size, c.options.legacy_windows, c.options.ascii_only))\n"
    body += "    c.print(Rule('title'))\n    c.print('A sentence long enough to wrap around at least once or twice when the console is narrow. ' * 2, style='red on #101010')\n"
    body += "    c.print(Panel('panel', style='bold blue'))\n    tb = Table('a', 'b'); tb.add_row('1', '2'); c.print(tb)\n    emit('out', c.file.getvalue())\n"
    body += "run('main', scn)\n"
    add(sid, body)


# =================================================================================================
# cells.*  (cell widths, set_cell_size, segment splitting, wrapping and cropping of wide text)
# =================================================================================================

CELL_CHARS = ["a", "b", "Z", " ", "-", "\u00e9", "\u65e5", "\u672c", "\u8a9e", "\U0001f600", "\U0001f468\u200d\U0001f469", "\u200b", "\u0301",
              "\uff71", "\ud55c", "\u2192", "\uff57", "\u30c6", "\u00a0", "\u02ff", "\u0400", "\u0482", "\u0483", "1", "(", "\u2764\ufe0f"]


def rand_cell_text(rng, lo=0, hi=14):
    return "".join(rng.choice(CELL_CHARS) for _ in range(rng.randint(lo, hi)))


def gen_cells(rng, sid):
    kind = rng.choice(["setsize", "setsize", "split", "wrap", "crop", "table", "line", "split", "len"])
    s = rand_cell_text(rng, 1 if kind != "len" else 0)
    body = ""
    if kind == "setsize":
        body += "from rich.cells import set_cell_size, cell_len\n"
        body += "def scn():\n    s = %r\n    for n in range(0, cell_len(s) + 3):\n        emit('set %%d' %% n, repr(set_cell_size(s, n)))\n" % s
    elif kind == "len":
        texts = [rand_cell_text(rng, 0, 12) for _ in range(6)]
        body += "from rich.cells import cell_len, get_character_cell_size\n"
        body += "def scn():\n    for s in %r:\n        emit('len', (cell_len(s), [get_character_cell_size(ch) for ch in s]))\n" % texts
    elif kind == "split":
        body += "def scn():\n    seg = Segment(%r, __import__('rich.style').style.Style(bold=True))\n" % s
        body += "    for n in range(0, seg.cell_length + 3):\n        a, b = seg.split_cells(n)\n        emit('split %d' % n, (a.text, b.text, str(a.style), str(b.style)))\n"
        body += "    emit('cut', [[(x.text) for x in line] for line in Segment.split_and_crop_lines([seg, Segment('\\n'), seg], 5)])\n"
    elif kind == "wrap":
        w = rng.choice([1, 2, 3, 4, 5, 7, 10])
        ov = rng.choice(["fold", "crop", "ellipsis"])
        body += "c = mk(width=%d, color=None)\n" % w
        body += "def scn():\n    c.print(Text(%r + ' ' + %r), overflow=%r)\n    c.print(Text(%r, no_wrap=True), overflow=%r)\n" % (s, rand_cell_text(rng, 3, 12), ov, s, ov)
        body += "run('main', scn)\nflush(c, 'main')\n"
        add(sid, HEADER_PLACEHOLDER + body)
        return
    elif kind == "crop":
        n = rng.randint(1, 8)
        body += "def scn():\n    t = Text(%r, style='red')\n    emit('trunc', repr(t.plain))\n    t.truncate(%d, overflow=%r)\n    emit('truncated', (t.plain, t.cell_len))\n" % (s, n, rng.choice(["crop", "ellipsis", None]))
        body += "    t2 = Text(%r)\n    t2.truncate(%d, overflow='ellipsis', pad=True)\n    emit('padded', (t2.plain, t2.cell_len))\n" % (s, n)
    elif kind == "table":
        w = rng.choice([8, 10, 14, 20])
        body += "c = mk(width=%d, color='standard')\n" % w
        body += "def scn():\n    tb = Table('h', 'x', box=box.ASCII)\n    tb.add_row(%r, %r)\n    tb.add_row(%r, %r)\n    c.print(tb)\n" % (s, rand_cell_text(rng, 1, 8), rand_cell_text(rng, 1, 10), s)
        body += "run('main', scn)\nflush(c, 'main')\n"
        add(sid, HEADER_PLACEHOLDER + body)
        return
    elif kind == "line":
        body += "def scn():\n    from rich.style import Style\n    line = [Segment(%r, Style(bold=True)), Segment(%r)]\n" % (s, rand_cell_text(rng, 0, 6))
        body += "    emit('len', Segment.get_line_length(line))\n"
        body += "    for w in (0, 1, 3, 6, 12):\n        emit('adjust %d' % w, [(x.text, str(x.style)) for x in Segment.adjust_line_length(line, w)])\n"
    else:
        body += "def scn():\n    from rich.style import Style\n    lines = [[Segment(%r, Style(italic=True))], [Segment(%r)], [Segment(%r)]]\n" % (s, rand_cell_text(rng, 0, 6), rand_cell_text(rng, 0, 6))
        body += "    for w, h in ((5, None), (8, 2), (3, 6), (0, 1), (12, 4)):\n        emit('shape %d %s' % (w, h), [[(x.text, str(x.style)) for x in line] for line in Segment.set_shape(lines, w, h, style=Style(bgcolor='red'))])\n"
        body += "    emit('shape-nl', [[(x.text) for x in line] for line in Segment.set_shape(lines, 6, 4, new_lines=True)])\n"
    body += "run('main', scn)\n"
    add(sid, HEADER_PLACEHOLDER + body)


HEADER_PLACEHOLDER = ""  # add() prepends HEADER itself; kept for readability of the call sites above


# =================================================================================================
# text.*
# =================================================================================================

MARKUPS = [
    "[b]bold[/b] plain", "[red]red [u]under[/u] red[/red] tail", "no markup at all", "[i]a[/i][b]b[/b][u]c[/u]",
    "[#ff8800]hex[/] and [on blue]bg[/on blue]", "esc \\[not a tag] x", "[bold red on white]all three[/]", "line one\n[green]line two[/green]\nthree",
    "[b]nested [i]deep [u]deeper[/u][/i][/b]", "[dim]d[/dim][reverse]r[/reverse][strike]s[/strike]", "[rgb(10,20,30)]rgb[/rgb(10,20,30)] x",
    "\u65e5\u672c[b]\u8a9e[/b] \U0001f600", "[b][/b] empty", "[color(5)]c5[/color(5)]", "a [link=http://x.y]link[/link] b",
]
ANSI_SAMPLES = [
    "\x1b[1mbold\x1b[0m plain", "\x1b[31mred\x1b[0m \x1b[42mgreen bg\x1b[0m", "\x1b[1;4;38;5;208mfancy\x1b[0m end", "\x1b[38;2;10;200;30mtruecolor\x1b[39m default",
    "plain\nnext \x1b[3mitalic\x1b[23m line", "\x1b[2mdim\x1b[22m \x1b[7mrev\x1b[27m \x1b[9mstrike\x1b[29m \x1b[5mblink\x1b[25m", "\x1b[1m\x1b[31mstacked\x1b[0m",
    "\x1b[91mbright\x1b[0m \x1b[101mbrightbg\x1b[0m", "\x1b[0;1;7mreset first\x1b[m", "no escapes", "\x1b[34m\u65e5\u672c\u8a9e\x1b[0m \u00e9", "\x1b[1mmulti\nline\x1b[0m\nplain",
    "\x1b[48;5;17mbg256\x1b[49m after", "\x1b[4;21mdouble?\x1b[0m", "unterminated \x1b[32mgreen",
]


def gen_text(rng, sid):
    kind = rng.choice(["markup", "markup", "ansi", "ansi", "divide", "repr"])
    body = pick_console(rng, widths=(20, 30, 50))
    if kind == "markup":
        m = rng.choice(MARKUPS)
        body += "def scn():\n    t = Text.from_markup(%r)\n    emit('markup', repr(t.markup))\n    t2 = Text.from_markup(t.markup)\n    emit('round', (t2.plain == t.plain, [(s.start, s.end, str(s.style)) for s in t2.spans]))\n" % m
        body += "    t3 = Text(%r, style=%r)\n    t3.stylize('bold', 1, 4)\n    t3.stylize('on red', 2, 6)\n    emit('markup2', repr(t3.markup))\n    c.print(t3)\n" % (rng.choice(["plain [x] text", "a]b[c", "[[double]]", "back\\slash [b]"]), rng.choice(["", "italic", "red"]))
    elif kind == "ansi":
        a = rng.choice(ANSI_SAMPLES)
        o = {}
        if rng.random() < 0.4:
            o["style"] = rng.choice(["on #202020", "bold", "dim"])
        if rng.random() < 0.3:
            o["justify"] = rng.choice(["center", "right"])
        if rng.random() < 0.3:
            o["no_wrap"] = True
        if rng.random() < 0.2:
            o["end"] = ""
        body += "def scn():\n    t = Text.from_ansi(%r%s)\n    emit('plain', repr(t.plain))\n    emit('spans', repr(t.spans))\n    c.print(t)\n" % (a, kw(o))
    elif kind == "divide":
        m = rng.choice(MARKUPS) + "\n" + rng.choice(MARKUPS)
        offs = sorted(rng.sample(range(1, 30), 3))
        body += "def scn():\n    t = Text.from_markup(%r)\n    t.stylize('underline', 2, 9)\n    t.stylize('on green', 5, 5)\n" % m
        body += "    for part in t.divide(%r):\n        emit('part', (part.plain, repr(part.spans)))\n" % offs
        body += "    for line in t.split('\\n'):\n        emit('line', (line.plain, repr(line.spans)))\n"
        body += "    w = t.wrap(c, %d)\n    emit('wrap', [(l.plain, repr(l.spans)) for l in w])\n" % rng.choice([5, 8, 12])
    else:
        body += "def scn():\n    from rich.style import Style\n    t = Text('hello world')\n    t.stylize(Style(bold=True), 0, 5)\n    t.stylize('red', 6, 11)\n    emit('repr', repr(t))\n    emit('spans', repr(t.spans))\n    emit('str', str(t.spans[0]))\n"
    body += "run('main', scn)\nflush(c, 'main')\n"
    add(sid, body)


# =================================================================================================
# log.*  (RichHandler)
# =================================================================================================


def gen_log(rng, sid):
    msg = rng.choice([
        "user 42 logged in from 10.0.0.7", "see file:///tmp/x/y.log and https://example.com/a?b=1", "[b]bold[/b] message with 3.14 and True",
        "ERROR CODE 17 occurred in module XYZ", "\u65e5\u672c\u8a9e message \U0001f600", "plain text",
    ])
    handler_opts = {"show_time": False, "show_path": False}
    if rng.random() < 0.4:
        handler_opts["markup"] = rng.choice([True, False])
    if rng.random() < 0.3:
        handler_opts["highlighter"] = "@" + rng.choice(["NULLHL", "UpperHL()"])
    if rng.random() < 0.2:
        handler_opts["keywords"] = ["user", "ERROR"]
    if rng.random() < 0.2:
        handler_opts["show_level"] = False
    extras = []
    for _ in range(rng.choice([1, 2, 3])):
        e = {}
        r = rng.random()
        if r < 0.3:
            e["highlighter"] = "@" + rng.choice(["NULLHL", "UpperHL()", "None"])
        elif r < 0.5:
            e["markup"] = rng.choice([True, False])
        elif r < 0.6:
            e["highlighter"] = "@NULLHL"
            e["markup"] = True
        extras.append((rng.choice(["debug", "info", "warning", "error"]), rng.choice([msg, "second 99 line"]), e))
    body = pick_console(rng, widths=(40, 60, 90))
    ho = ", ".join("%s=%s" % (k, v[1:] if isinstance(v, str) and v.startswith("@") else repr(v)) for k, v in handler_opts.items())
    body += "import logging\nfrom rich.logging import RichHandler\n"
    body += "def scn():\n    log = logging.getLogger('parity.%s')\n    log.handlers[:] = []\n    log.propagate = False\n    log.setLevel(logging.DEBUG)\n" % sid
    body += "    log.addHandler(RichHandler(console=c, %s))\n" % ho
    for lvl, m, e in extras:
        ex = ", ".join("%r: %s" % (k, v[1:] if isinstance(v, str) and v.startswith("@") else repr(v)) for k, v in e.items())
        body += "    log.%s(%r, extra={%s})\n" % (lvl, m, ex)
    body += "run('main', scn)\nflush(c, 'main')\n"
    add(sid, body)


# =================================================================================================
# pad.*  (Padding / Layout heights)
# =================================================================================================


def gen_pad(rng, sid):
    pad = rng.choice(["1", "(1, 2)", "(0, 3, 1, 0)", "(2, 1, 2, 1)", "(1, 0)", "0"])
    kind = rng.choice(["lines", "lines", "layout", "panel_h", "table"])
    body = pick_console(rng, widths=(20, 30, 40), height=rng.choice([10, 14, 20]))
    inner = rng.choice(['"hi\\nthere"', 'Text("styled", style="red")', '"x"', 'Pretty([1, 2, 3])', '"a\\nb\\nc\\nd\\ne\\nf\\ng"'])
    if kind == "lines":
        h = rng.choice([4, 6, 9, 12])
        w = rng.choice([10, 16, 24])
        body += "def scn():\n    lines = c.render_lines(Padding(%s, %s, style='on blue'), c.options.update_dimensions(%d, %d), pad=True)\n" % (inner, pad, w, h)
        body += "    emit('lines', [[(s.text, str(s.style)) for s in line] for line in lines])\n"
    elif kind == "layout":
        body += "from rich.layout import Layout\ndef scn():\n    lay = Layout()\n    lay.split_column(Layout(Padding(%s, %s), name='a', size=%d), Layout(Panel(Padding(%s, %s)), name='b'))\n    c.print(lay)\n" % (inner, pad, rng.choice([4, 6]), inner, pad)
    elif kind == "panel_h":
        body += "def scn():\n    c.print(Panel(Padding(%s, %s), height=%d))\n    c.print(Padding(%s, %s))\n" % (inner, pad, rng.choice([5, 8]), inner, pad)
    else:
        body += "def scn():\n    tb = Table('a', 'b')\n    tb.add_row(Padding(%s, %s), 'x')\n    c.print(tb)\n" % (inner, pad)
    body += "run('main', scn)\nflush(c, 'main')\n"
    add(sid, body)


# =================================================================================================
# mix.*  (interactions)
# =================================================================================================


def gen_mix(rng, sid):
    kind = rng.choice(["tree_in_table", "json_in_tree", "pretty_in_tree", "nested_tree", "json_cols", "table_in_tree", "cast_tree"])
    body = pick_console(rng, widths=(30, 40, 60, 80), record=rng.random() < 0.3)
    ind = rng.choice([None, 1, 2, 4, "\t", "..", "\u2192 "])
    ind_s = repr(ind) if ind is not None else "None"
    v = rng.choice(["top", "middle", "bottom"])
    if kind == "tree_in_table":
        body += ("def scn():\n    t = Tree('root', hide_root=True)\n    a = t.add('alpha\\nline2', guide_style='bold red')\n    a.add('a1')\n    a.add('a2')\n    t.add('beta')\n"
                 "    tb = Table('name', Column('tree', vertical=%r), Column('json', vertical=%r), show_lines=True)\n"
                 "    tb.add_row('x', t, JSON('{\"k\": [1, 2, {\"z\": null}]}', indent=%s))\n    tb.add_row('y', 'short', 'one')\n    c.print(tb)\n") % (v, rng.choice(["top", "middle", "bottom"]), ind_s)
    elif kind == "json_in_tree":
        body += ("def scn():\n    t = Tree(JSON('{\"a\": [1, 2]}', indent=%s), hide_root=%r)\n    t.add(JSON.from_data({'b': {'c': None}, 'd': [True, 'x'*20]}, indent=%s, sort_keys=True))\n    t.add('plain').add(Pretty({'x': (1, 2)}))\n    c.print(t)\n") % (ind_s, rng.choice([True, False]), ind_s)
    elif kind == "pretty_in_tree":
        obj = gen_obj(rng, 4)
        body += ("def scn():\n    obj = %s\n    t = Tree('objects', hide_root=%r, guide_style='dim')\n    t.add(Pretty(obj, max_depth=%d))\n    t.add(Pretty(obj, max_depth=%d, expand_all=True))\n    c.print(t)\n") % (obj, rng.choice([True, False]), rng.choice([1, 2]), rng.choice([2, 3]))
    elif kind == "nested_tree":
        body += ("def scn():\n    inner = Tree('inner-root', hide_root=%r)\n    inner.add('i1').add('i1a')\n    inner.add('i2')\n"
                 "    outer = Tree('outer-root', hide_root=%r)\n    o1 = outer.add(inner)\n    outer.add('o2').add(Panel(inner, expand=False))\n    c.print(outer)\n") % (rng.choice([True, False]), rng.choice([True, False]))
    elif kind == "json_cols":
        body += ("def scn():\n    c.print(Columns([JSON.from_data({'a': i, 'b': [i] * 3}, indent=%s) for i in range(3)]))\n    c.print_json('{\"wide\": \"%s\"}', indent=%s)\n") % (ind_s, "w" * 50, ind_s)
    elif kind == "table_in_tree":
        body += ("def scn():\n    tb = Table('a', Column('b', vertical=%r), box=box.SQUARE)\n    tb.add_row('1\\n2\\n3', 'x')\n    tb.add_row('single', 'y\\nz')\n"
                 "    t = Tree('root', hide_root=True)\n    t.add(tb)\n    t.add('tail').add(tb)\n    c.print(t)\n    c.print(Panel(t))\n") % v
    else:
        body += ("def scn():\n    t = Tree(RStr(), hide_root=%r)\n    t.add(RHead())\n    t.add(RPanel())\n    n = t.add(Same(2))\n    n.add(Ping())\n    c.print(t)\n    tb = Table('a')\n    tb.add_row(RHeadStr())\n    c.print(tb)\n") % rng.choice([True, False])
    body += "run('main', scn)\nflush(c, 'main')\n"
    if "record=True" in body:
        body += "exported(c, 'rec')\n"
    add(sid, body)


# =================================================================================================
# export.*  (HTML / text export and save_html of recorded output)
# =================================================================================================


def gen_export(rng, sid):
    body = "import os, tempfile\nc = mk(width=%d, color=%r, record=True)\n" % (rng.choice([30, 50, 70]), rng.choice(["truecolor", "256", "standard"]))
    parts = rng.sample([
        "c.print('caf\\u00e9 <b>&amp;</b> \\u65e5\\u672c\\u8a9e \\U0001f600 \"quotes\" it\\'s')",
        "c.print(Panel('<panel> & text', title='\\u2713 t'))",
        "tb = Table('\\u00e9', '<x>'); tb.add_row('\\u65e5\\u672c', 'a&b'); c.print(tb)",
        "t = Tree('root \\u2192', hide_root=%r); t.add('<leaf> &').add('\\u00fc'); c.print(t)" % rng.choice([True, False]),
        "c.print_json('{\"k\": \"\\u00e9 <&>\", \"n\": [1, 2]}', indent=%r)" % rng.choice([None, 1, 2, "\\t"]),
        "c.print(Pretty({'a': ['\\u00e9', (1, 2)], 'b': {'<c>': 3}}, max_depth=%d))" % rng.choice([1, 2, 3]),
        "c.print(Text.from_ansi('\\x1b[1;31mred bold\\x1b[0m <tag>'))",
        "c.rule('\\u2500 rule \\u2500')",
    ], rng.choice([3, 4, 5]))
    body += "def scn():\n" + "".join("    %s\n" % p for p in parts)
    body += "run('main', scn)\nflush(c, 'main')\n"
    body += "exported(c, 'rec')\n"
    body += ("d = tempfile.mkdtemp()\np = os.path.join(d, 'out.html')\nrun('save', lambda: c.save_html(p, inline_styles=%r))\n"
             "emit('saved', open(p, 'rb').read().decode('utf-8'))\n"
             "p2 = os.path.join(d, 'out.txt')\nrun('save text', lambda: c.save_text(p2, styles=%r))\nemit('saved text', open(p2, 'rb').read().decode('utf-8'))\n") % (rng.choice([True, False]), rng.choice([True, False]))
    add(sid, body)


# =================================================================================================
# regress.*  (areas the change set does not touch: must stay as they are)
# =================================================================================================

REGRESS = [
    "c.print(Panel('hello world', title='t', subtitle='s', border_style='green'))",
    "c.print(Panel('left', box=box.DOUBLE, expand=False, padding=(1, 3)))",
    "c.rule('section', style='red')\nc.print(Rule(characters='=*'))",
    "c.print(Columns(['alpha', 'beta', 'gamma', 'delta', 'epsilon'] * 3, equal=True, expand=True))",
    "c.print(Align.center('centered'), Align.right('right'))",
    "c.print('[b]markup[/b] [i]emoji[/i] :thumbs_up: :smiley: 12.5 True None http://a.b/c')",
    "from rich.bar import Bar\nc.print(Bar(100, 20, 70, width=30))",
    "from rich.syntax import Syntax\nc.print(Syntax('def f(x):\\n    return x + 1  # hi\\n', 'python', line_numbers=True, theme='monokai'))",
    "from rich.markdown import Markdown\nc.print(Markdown('# Title\\n\\nsome *emphasis* and **bold**\\n\\n* a\\n* b\\n\\n> quote'))",
    "from rich.style import Style\nc.print(Text('styled', style=Style(color='red', bgcolor='blue', bold=True, underline=True)))",
    "from rich.color import Color\nfor name in ('red', '#336699', 'color(100)', 'bright_green', 'default'):\n    col = Color.parse(name)\n    emit('color', (col.name, col.type.name, str(col.get_truecolor())))",
    "tb = Table('a', 'b', title='plain table')\ntb.add_row('1', '2')\ntb.add_row('3', '4')\nc.print(tb)",
    "from rich.progress import Progress, BarColumn, TextColumn\nfrom rich.live import Live\np = Progress(TextColumn('{task.description}'), BarColumn(bar_width=20), TextColumn('{task.percentage:>3.0f}%'), console=c, auto_refresh=False)\nt = p.add_task('job', total=10, completed=4)\nc.print(p.make_group() if hasattr(p, 'make_group') else p)",
    "c.print(Padding('pad', (1, 4), style='on blue'))",
    "from rich.styled import Styled\nc.print(Styled(Panel('s'), 'bold magenta'))",
    "c.print('x' * 100, overflow='ellipsis', no_wrap=True)\nc.print('word ' * 30, justify='full')",
    "c.print(Text('abc def ghi', style='red'), justify='right')\nc.print('a', 'b', sep='|', end='!\\n')",
    "from rich.emoji import Emoji\nc.print(Emoji('smile'), Emoji.replace('x :cat: y'))",
    "c.print('[link=https://x.y]noid[/link]' if False else '[b u]attrs[/]')\nc.print('[#ff00ff on #00ffff]hex[/]')",
    "from rich.containers import Lines\nc.print(Text('one two three four five six seven').wrap(c, 8, justify='center'))",
    "c.print(Pretty({'a': [1, 2, 3], 'b': ('x', None, True), 'c': {'d': 4.5}}))",
    "pprint({'k': list(range(40))}, console=c)",
    "from rich.spinner import Spinner\nc.print(Spinner('dots', 'loading').render(0))",
    "c.print(Text('a\\tb\\tc'), Text('trail   '), Text('  lead'))\nc.print(Text('tabs\\tinside', tab_size=4))",
]


def gen_regress(rng, sid, idx):
    body = pick_console(rng, widths=(30, 40, 60, 80), record=rng.random() < 0.3)
    code = REGRESS[idx % len(REGRESS)]
    body += "def scn():\n" + "".join("    %s\n" % l for l in code.split("\n"))
    body += "run('main', scn)\nflush(c, 'main')\n"
    if "record=True" in body:
        body += "exported(c, 'rec')\n"
    add(sid, body)


# =================================================================================================


def build():
    counts = [
        ("tree", 90, gen_tree), ("json", 80, gen_json), ("pretty", 60, gen_pretty), ("table", 70, gen_table),
        ("cast", 40, gen_cast), ("env", 40, gen_env), ("cells", 50, gen_cells), ("text", 36, gen_text),
        ("log", 16, gen_log), ("pad", 20, gen_pad), ("mix", 40, gen_mix), ("export", 12, gen_export),
    ]
    for ci, (cat, n, fn) in enumerate(counts):
        rng = random.Random(20261013 * 31 + ci)
        for i in range(n):
            fn(rng, "%s.%03d" % (cat, i))
    rng = random.Random(777)
    for i in range(len(REGRESS) * 2):
        gen_regress(rng, "regress.%03d" % i, i)


def main():
    build()
    OUT.mkdir(parents=True, exist_ok=True)
    for old in OUT.iterdir():
        if old.is_dir():
            shutil.rmtree(old)
        else:
            old.unlink()
    support = HERE / "corpus_support"
    for f in support.iterdir():
        shutil.copy(f, OUT / f.name)
    kept = []
    dropped = []
    for sid in sorted(SCENARIOS):
        (OUT / (sid + ".py")).write_text(SCENARIOS[sid])
        kept.append(sid)
    (OUT / "cases.txt").write_text("".join("%s\t1\n" % s for s in kept))
    print("scenarios: %d written, %d dropped" % (len(kept), len(dropped)))
    for d in dropped:
        print("dropped", d)


if __name__ == "__main__":
    main()
