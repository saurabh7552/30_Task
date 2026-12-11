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
c = mk(width=80, color='256')
def scn():
    t = Tree(Text.from_markup("[b]x[/b] y [green]z[/green]"), highlight=True)
    n1 = t.add(Panel("boxed", expand=False), highlight=True)
    n2 = n1.add(":file_folder: folder", guide_style='dim', expanded=False)
    n3 = n2.add("é́ combining", style='italic cyan', guide_style='underline', highlight=True)
    n4 = n1.add(Pretty({"a": [1, 2]}))
    n5 = n4.add("é́ combining", guide_style='bold on white')
    n6 = n4.add("a long label that is meant to wrap when the available width gets small enough", guide_style='underline', expanded=False)
    n7 = n4.add("[red]red[/red] [u]under[/u]", guide_style='underline')
    n8 = n4.add("https://example.com/a/b 3.14 True None", guide_style='bold', expanded=False)
    n9 = t.add("日本語のラベル", guide_style='on yellow')
    n10 = n9.add("😀 emoji label", guide_style='blue', highlight=True)
    n11 = n10.add("https://example.com/a/b 3.14 True None", style='underline', guide_style='underline')
    n12 = n10.add("tab\tchar", expanded=False)
    n13 = n9.add(Text.from_markup("[b]x[/b] y [green]z[/green]"), guide_style='blue')
    n14 = n13.add("tab\tchar", style='dim')
    n15 = n13.add(Text.from_markup("[b]x[/b] y [green]z[/green]"), style='reverse', guide_style='blue')
    c.print(Panel(t, title='tree'))
run('main', scn)
flush(c, 'main')
