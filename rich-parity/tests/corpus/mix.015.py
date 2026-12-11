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
    tb = Table('a', Column('b', vertical='middle'), box=box.SQUARE)
    tb.add_row('1\n2\n3', 'x')
    tb.add_row('single', 'y\nz')
    t = Tree('root', hide_root=True)
    t.add(tb)
    t.add('tail').add(tb)
    c.print(t)
    c.print(Panel(t))
run('main', scn)
flush(c, 'main')
