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
c = mk(width=30, color='standard')
def scn():
    t = Tree("root", guide_style='bold')
    n1 = t.add(Text.from_markup("[b]x[/b] y [green]z[/green]"), expanded=False)
    n2 = n1.add(Text.from_markup("[b]x[/b] y [green]z[/green]"), guide_style='blue')
    n3 = n2.add("tab\tchar")
    n4 = n3.add("é́ combining")
    n5 = t.add("a\nb\nc", expanded=False)
    n6 = t.add("😀 emoji label", style='underline', expanded=False)
    n7 = n6.add("[red]red[/red] [u]under[/u]")
    n8 = n6.add("root", guide_style='bold', highlight=True)
    n9 = n8.add("😀 emoji label", highlight=True)
    n10 = n9.add(Text.from_markup("[b]x[/b] y [green]z[/green]"), guide_style='italic magenta')
    n11 = n9.add("https://example.com/a/b 3.14 True None", guide_style='underline')
    n12 = n6.add("é́ combining", style='bold yellow on blue', guide_style='italic magenta')
    n13 = t.add("tab\tchar", style='reverse', guide_style='italic magenta', expanded=False)
    n14 = n13.add("beta gamma", style='green')
    n15 = n14.add("https://example.com/a/b 3.14 True None", style='bold yellow on blue', guide_style='dim')
    n16 = n15.add("[red]red[/red] [u]under[/u]", guide_style='dim')
    n17 = n13.add(Text.from_markup("[b]x[/b] y [green]z[/green]"), guide_style='dim')
    n18 = n17.add(Pretty({"a": [1, 2]}), style='bold yellow on blue')
    n19 = n18.add("[red]red[/red] [u]under[/u]", guide_style='bold on white')
    n20 = n18.add("日本語のラベル", highlight=True)
    n21 = n17.add("a long label that is meant to wrap when the available width gets small enough", highlight=True)
    n22 = n21.add("a\nb\nc", guide_style='italic magenta', expanded=False)
    n23 = n21.add("a\nb\nc", guide_style='bold on white')
    c.print(Panel(t, title='tree'))
run('main', scn)
flush(c, 'main')
