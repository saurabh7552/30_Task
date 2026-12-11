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
    t = Tree("x" * 30, highlight=True)
    n1 = t.add("日本語のラベル", style='italic cyan')
    n2 = n1.add(JSON('{"k": [1, 2]}'), style='bold yellow on blue', guide_style='on yellow', expanded=False, highlight=True)
    n3 = n2.add("two\nlines", guide_style='underline')
    n4 = n2.add("日本語のラベル", style='green')
    n5 = n2.add("two\nlines", style='reverse', highlight=True)
    n6 = n1.add("日本語のラベル")
    n7 = n1.add(Text.from_markup("[b]x[/b] y [green]z[/green]"), style='on red')
    n8 = n7.add("x" * 30)
    n9 = n7.add("[b]bold[/b] and [i]italic[/i]")
    n10 = n7.add(Text.from_markup("[b]x[/b] y [green]z[/green]"))
    n11 = n7.add("a long label that is meant to wrap when the available width gets small enough", guide_style='uu green')
    n12 = n1.add("[red]red[/red] [u]under[/u]", style='italic cyan', guide_style='italic magenta')
    n13 = n12.add("root", style='italic cyan', expanded=False)
    n14 = n12.add(Panel("boxed", expand=False))
    n15 = n12.add(Panel("boxed", expand=False))
    n16 = t.add("a\nb\nc")
    n17 = n16.add(Text.from_markup("[b]x[/b] y [green]z[/green]"))
    n18 = n17.add("beta gamma", style='dim', expanded=False)
    n19 = n17.add("😀 emoji label", guide_style='underline', expanded=False)
    n20 = t.add("root", guide_style='blue')
    n21 = n20.add("a long label that is meant to wrap when the available width gets small enough", highlight=True)
    n22 = n20.add(Text.from_markup("[b]x[/b] y [green]z[/green]"))
    n23 = n20.add("[b]bold[/b] and [i]italic[/i]", style='green', highlight=True)
    n24 = n23.add("a\nb\nc", highlight=True)
    c.print(t)
run('main', scn)
flush(c, 'main')
