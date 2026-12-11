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
c = mk(width=24, color=None)
def scn():
    t = Tree("[b]bold[/b] and [i]italic[/i]", highlight=True, hide_root=True)
    n1 = t.add(Text.from_markup("[b]x[/b] y [green]z[/green]"))
    n2 = n1.add("[red]red[/red] [u]under[/u]", style='dim', guide_style='blue')
    n3 = n2.add("alpha", highlight=True)
    n4 = n2.add("[b]bold[/b] and [i]italic[/i]", style='green', guide_style='bold red')
    n5 = n2.add("tab\tchar", style='bold yellow on blue', expanded=False, highlight=True)
    n6 = n2.add("beta gamma", guide_style='bold red', highlight=True)
    n7 = n1.add(Panel("boxed", expand=False), style='italic cyan', guide_style='blue')
    n8 = n7.add("[red]red[/red] [u]under[/u]", style='bold', guide_style='uu green', highlight=True)
    c.print(t)
run('main', scn)
flush(c, 'main')
