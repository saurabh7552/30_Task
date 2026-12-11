from _h import *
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
c = mk(width=30, color='truecolor')
def scn():
    t = Text.from_ansi('\x1b[38;2;10;200;30mtruecolor\x1b[39m default', no_wrap=True)
    emit('plain', repr(t.plain))
    emit('spans', repr(t.spans))
    c.print(t)
run('main', scn)
flush(c, 'main')
