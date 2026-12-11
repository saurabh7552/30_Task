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
c = mk(width=20, color=None, record=True)
def scn():
    t = Tree(Panel("boxed", expand=False))
    n1 = t.add("alpha", expanded=False)
    n2 = t.add("[red]red[/red] [u]under[/u]")
    n3 = n2.add("beta gamma")
    n4 = n3.add("[red]red[/red] [u]under[/u]", style='bold yellow on blue', expanded=False)
    n5 = n2.add(Text("styled", style="magenta"), expanded=False)
    n6 = n5.add("beta gamma", style='green')
    n7 = n5.add(":file_folder: folder")
    c.print(t)
run('main', scn)
flush(c, 'main')
exported(c, 'rec')
