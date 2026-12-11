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
    t = Tree("[red]red[/red] [u]under[/u]", guide_style='underline', hide_root=True)
    n1 = t.add("é́ combining", style='bold', highlight=True)
    n2 = n1.add("[red]red[/red] [u]under[/u]", highlight=True)
    n3 = n2.add("[red]red[/red] [u]under[/u]", style='dim')
    n4 = t.add(Pretty({"a": [1, 2]}), style='bold', guide_style='blue')
    n5 = n4.add("😀 emoji label", highlight=True)
    n6 = n5.add("日本語のラベル")
    n7 = n5.add("[red]red[/red] [u]under[/u]", guide_style='dim')
    n8 = n5.add("[red]red[/red] [u]under[/u]")
    n9 = n5.add("https://example.com/a/b 3.14 True None", highlight=True)
    c.print(Panel(t, title='tree'))
run('main', scn)
flush(c, 'main')
