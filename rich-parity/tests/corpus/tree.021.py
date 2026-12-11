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
c = mk(width=80, color=None)
def scn():
    t = Tree("root", style='italic cyan', guide_style='uu green', hide_root=True)
    n1 = t.add("beta gamma")
    n2 = n1.add("é́ combining", guide_style='underline', highlight=True)
    n3 = n1.add("[red]red[/red] [u]under[/u]")
    n4 = t.add("😀 emoji label", style='on red', expanded=False)
    n5 = n4.add(Panel("boxed", expand=False), style='dim')
    n6 = t.add(Text("styled", style="magenta"), highlight=True)
    n7 = n6.add("é́ combining", guide_style='uu green', highlight=True)
    n8 = n6.add("x" * 30, guide_style='uu green', highlight=True)
    c.print(Columns([t, 'beta', t]))
run('main', scn)
flush(c, 'main')
