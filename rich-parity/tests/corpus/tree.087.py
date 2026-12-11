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
c = mk(width=16, color='standard')
def scn():
    t = Tree(Panel("boxed", expand=False), guide_style='bold', highlight=True)
    t.add("😀 emoji label")
    t.add("[red]red[/red] [u]under[/u]", style='green')
    c.print(t)
run('main', scn)
flush(c, 'main')
