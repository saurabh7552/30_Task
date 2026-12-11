#!/usr/bin/env python3
"""Run scenario programs against one rich tree, forking per scenario from a process that has the
library already imported (a fresh interpreter per scenario costs more than the scenarios themselves).

    PYTHONPATH=<tree holding rich/> python3 runner.py CORPUS_DIR OUT_DIR [ID ...]

For every scenario id: OUT_DIR/<id>.out (stdout), <id>.err (stderr tail), <id>.code (exit status).
A scenario is executed as __main__ in a forked child with stdin at /dev/null, so an exception, os._exit,
a recursion blow-up or an alarm only affects that scenario.
"""
import os
import signal
import sys
import traceback

corpus, out = sys.argv[1], sys.argv[2]
ids = sys.argv[3:] or [l.split("\t")[0] for l in open(os.path.join(corpus, "cases.txt")).read().split("\n") if l.strip()]
sys.path.insert(1, corpus)
sys.dont_write_bytecode = True
os.makedirs(out, exist_ok=True)

# preload what every scenario imports
import _h  # noqa: E402,F401
import rich  # noqa: E402,F401
from rich import box  # noqa: E402,F401
from rich.columns import Columns  # noqa: E402,F401
from rich.console import Console, Group  # noqa: E402,F401
from rich.json import JSON  # noqa: E402,F401
from rich.layout import Layout  # noqa: E402,F401
from rich.logging import RichHandler  # noqa: E402,F401
from rich.measure import Measurement  # noqa: E402,F401
from rich.padding import Padding  # noqa: E402,F401
from rich.panel import Panel  # noqa: E402,F401
from rich.pretty import Pretty  # noqa: E402,F401
from rich.table import Table  # noqa: E402,F401
from rich.text import Text  # noqa: E402,F401
from rich.tree import Tree  # noqa: E402,F401

devnull = os.open(os.devnull, os.O_RDONLY)
for sid in ids:
    src = open(os.path.join(corpus, sid + ".py"), encoding="utf-8").read()
    sys.stdout.flush()
    sys.stderr.flush()
    pid = os.fork()
    if pid == 0:
        code = 0
        try:
            signal.alarm(150)
            fo = os.open(os.path.join(out, sid + ".out"), os.O_WRONLY | os.O_CREAT | os.O_TRUNC)
            fe = os.open(os.path.join(out, sid + ".err"), os.O_WRONLY | os.O_CREAT | os.O_TRUNC)
            os.dup2(devnull, 0)
            os.dup2(fo, 1)
            os.dup2(fe, 2)
            try:
                exec(compile(src, sid + ".py", "exec"), {"__name__": "__main__", "__file__": sid + ".py"})
            except SystemExit as e:
                code = e.code if isinstance(e.code, int) else (0 if e.code is None else 1)
            except BaseException:  # noqa: BLE001
                traceback.print_exc()
                code = 1
            sys.stdout.flush()
            sys.stderr.flush()
        finally:
            os._exit(code)
    _, status = os.waitpid(pid, 0)
    if os.WIFSIGNALED(status):
        code = 128 + os.WTERMSIG(status)
    else:
        code = os.WEXITSTATUS(status)
    with open(os.path.join(out, sid + ".code"), "w") as f:
        f.write("%d\n" % code)
