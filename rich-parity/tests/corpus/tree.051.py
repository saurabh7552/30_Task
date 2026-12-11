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
c = mk(width=20, color='256')
def scn():
    t = Tree(Text("styled", style="magenta"), guide_style='bold on white', hide_root=True)
    n1 = t.add("root")
    c.print(t)
run('main', scn)
flush(c, 'main')
