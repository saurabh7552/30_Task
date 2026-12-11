"""Helpers shared by the generated parity scenarios (tests/corpus/*.py import this module).

Everything here only uses the public rich API. Scenarios write their observations to stdout; the
verifier compares the bytes produced against the reference package with those produced against the
candidate tree (stdout and exit code).
"""
import io
import sys
from collections import Counter, OrderedDict, defaultdict, deque, namedtuple
from dataclasses import dataclass, field
from typing import Any, List, Optional

import attr

import rich.repr
from rich.console import Console
from rich.highlighter import NullHighlighter, RegexHighlighter
from rich.panel import Panel
from rich.text import Text


class Buf(io.StringIO):
    """In-memory console file with a configurable encoding attribute (drives ascii_only)."""

    def __init__(self, encoding="utf-8"):
        super().__init__()
        self._enc = encoding

    @property
    def encoding(self):
        return self._enc


def mk(width=60, color="truecolor", height=None, encoding="utf-8", record=False, terminal=True, **kw):
    buf = Buf(encoding)
    kw.setdefault("legacy_windows", False)
    kw.setdefault("_environ", {})
    c = Console(
        file=buf,
        width=width,
        height=height,
        force_terminal=terminal,
        color_system=color,
        record=record,
        **kw,
    )
    c._buf = buf
    return c


def emit(label, text):
    out = sys.stdout.buffer
    out.write(("=== %s\n" % label).encode("utf-8"))
    out.write(str(text).encode("utf-8", "backslashreplace"))
    out.write(b"\n")


def flush(c, label=""):
    emit(label, c._buf.getvalue())
    c._buf.seek(0)
    c._buf.truncate()


def run(label, fn):
    """Run fn; an exception is reported as an observation instead of ending the scenario."""
    try:
        fn()
    except BaseException as e:  # noqa: BLE001 - the exception is the observation
        emit(label, "EXC %s: %s" % (type(e).__name__, e))


def show(c, label, *renderables, **kw):
    def go():
        c.print(*renderables, **kw)

    run(label, go)
    flush(c, label)


def exported(c, label):
    """Observe the recorded output through the export paths."""
    emit(label + " text", repr(c.export_text(clear=False)))
    emit(label + " styled", repr(c.export_text(styles=True, clear=False)))
    emit(label + " html", c.export_html(inline_styles=True, clear=False))
    emit(label + " html-css", c.export_html(clear=False))


# ---- sample objects -------------------------------------------------------------------------------


class Thing:
    def __repr__(self):
        return "Thing()"


def dflt_repr(o):
    return repr(o)


def dflt_name(o):
    return {"type": type(o).__name__}


def dflt_fail(o):
    raise ValueError("cannot encode %s" % type(o).__name__)


@dataclass
class DC:
    a: Any = None
    b: Any = None
    c: List[Any] = field(default_factory=list)
    hidden: int = field(default=7, repr=False)


@attr.define
class AT:
    x: Any = None
    y: Any = None
    z: Any = attr.field(default=3, repr=False)


class RR:
    def __init__(self, *args, **kw):
        self.args = args
        self.kw = kw

    def __rich_repr__(self):
        yield from self.args
        for k, v in self.kw.items():
            yield k, v

    def __repr__(self):
        return "%s<%d,%s>" % (type(self).__name__, len(self.args), ",".join(self.kw))


class Ang:
    def __init__(self, *args, **kw):
        self.args = args
        self.kw = kw

    def __rich_repr__(self):
        yield from self.args
        for k, v in self.kw.items():
            yield k, v

    def __repr__(self):
        return "%s<%d,%s>" % (type(self).__name__, len(self.args), ",".join(self.kw))

    __rich_repr__.angular = True


@rich.repr.auto
class Auto:
    def __init__(self, a, b=1, c=None):
        self.a = a
        self.b = b
        self.c = c

    def __repr__(self):
        return "Auto<>"


class Plain:
    def __init__(self, tag="p"):
        self.tag = tag

    def __repr__(self):
        return "Plain<%s>" % self.tag


NT = namedtuple("NT", ["left", "right"])


# ---- __rich__ chains ------------------------------------------------------------------------------


class RStr:
    def __rich__(self):
        return "[b]rich-str[/b] 12 http://x.y"

    def __repr__(self):
        return "RStr()"


class RText:
    def __rich__(self):
        return Text("rich-text", style="green")

    def __repr__(self):
        return "RText()"


class RPanel:
    def __rich__(self):
        return Panel("inside", expand=False)

    def __repr__(self):
        return "RPanel()"


class RTail:
    def __rich__(self):
        return Text("end of chain", style="red")

    def __repr__(self):
        return "RTail()"


class RMid:
    def __rich__(self):
        return RTail()

    def __repr__(self):
        return "RMid()"


class RHead:
    def __rich__(self):
        return RMid()

    def __repr__(self):
        return "RHead()"


class RHeadStr:
    def __rich__(self):
        return RStr()

    def __repr__(self):
        return "RHeadStr()"


class RLong3:
    def __rich__(self):
        return RHead()

    def __repr__(self):
        return "RLong3()"


class Same:
    def __init__(self, n):
        self.n = n

    def __rich__(self):
        return Same(self.n - 1) if self.n > 0 else "same-type chain finished"

    def __repr__(self):
        return "Same(%d)" % self.n


class Ping:
    def __rich__(self):
        return Pong()

    def __repr__(self):
        return "Ping()"


class Pong:
    def __rich__(self):
        return Ping()

    def __repr__(self):
        return "Pong()"


class Anything:
    """Claims to have every attribute (like a mock)."""

    def __getattr__(self, name):
        if name.startswith("__") and name.endswith("__"):
            raise AttributeError(name)
        return self

    def __repr__(self):
        return "Anything()"


class UpperHL(RegexHighlighter):
    base_style = "repr."
    highlights = [r"(?P<number>\d+)", r"(?P<str>\b[A-Z]{2,}\b)"]


NULLHL = NullHighlighter()
