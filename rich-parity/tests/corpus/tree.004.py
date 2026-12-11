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
c = mk(width=80, color='256', record=True)
def scn():
    t = Tree("[b]bold[/b] and [i]italic[/i]", highlight=True, hide_root=True)
    n1 = t.add("[b]bold[/b] and [i]italic[/i]", guide_style='italic magenta', highlight=True)
    n2 = t.add("[red]red[/red] [u]under[/u]")
    n3 = n2.add("https://example.com/a/b 3.14 True None", guide_style='blue')
    n4 = n2.add("root", highlight=True)
    n5 = n4.add(Text.from_markup("[b]x[/b] y [green]z[/green]"), style='dim')
    n6 = n4.add("[b]bold[/b] and [i]italic[/i]")
    n7 = n4.add("日本語のラベル", style='bold', guide_style='on yellow', highlight=True)
    n8 = n4.add("[b]bold[/b] and [i]italic[/i]")
    c.print(t)
run('main', scn)
flush(c, 'main')
exported(c, 'rec')
