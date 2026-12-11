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
c = mk(width=20, color='truecolor', legacy_windows=True)
def scn():
    t = Tree("[red]red[/red] [u]under[/u]", hide_root=True)
    n1 = t.add("alpha", guide_style='uu green')
    n2 = n1.add("beta gamma", style='dim', guide_style='italic magenta')
    n3 = n1.add(Panel("boxed", expand=False), style='dim')
    n4 = n1.add("[red]red[/red] [u]under[/u]", style='bold', highlight=True)
    n5 = n1.add(Text.from_markup("[b]x[/b] y [green]z[/green]"))
    c.print(t)
run('main', scn)
flush(c, 'main')
