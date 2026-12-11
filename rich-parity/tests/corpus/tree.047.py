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
c = mk(width=80, color='truecolor')
def scn():
    t = Tree(Panel("boxed", expand=False), style='italic cyan', hide_root=True)
    n1 = t.add(JSON('{"k": [1, 2]}'))
    n2 = n1.add("a\nb\nc", guide_style='italic magenta', highlight=True)
    c.print(Columns([t, 'beta', t]))
run('main', scn)
flush(c, 'main')
