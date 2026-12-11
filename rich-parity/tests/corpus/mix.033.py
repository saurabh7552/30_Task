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
c = mk(width=80, color=None, legacy_windows=True)
def scn():
    inner = Tree('inner-root', hide_root=False)
    inner.add('i1').add('i1a')
    inner.add('i2')
    outer = Tree('outer-root', hide_root=False)
    o1 = outer.add(inner)
    outer.add('o2').add(Panel(inner, expand=False))
    c.print(outer)
run('main', scn)
flush(c, 'main')
