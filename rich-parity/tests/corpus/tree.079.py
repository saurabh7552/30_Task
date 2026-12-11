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
c = mk(width=80, color='truecolor')
def scn():
    t = Tree("a long label that is meant to wrap when the available width gets small enough", guide_style='blue')
    n1 = t.add("[red]red[/red] [u]under[/u]", style='reverse', highlight=True)
    n2 = n1.add("[red]red[/red] [u]under[/u]")
    n3 = n2.add("alpha", guide_style='dim')
    n4 = t.add(JSON('{"k": [1, 2]}'), guide_style='on yellow')
    n5 = n4.add("日本語のラベル", style='underline', guide_style='on yellow', highlight=True)
    n6 = n5.add("root", style='dim')
    n7 = n5.add("beta gamma", guide_style='bold on white', highlight=True)
    n8 = t.add(Text.from_markup("[b]x[/b] y [green]z[/green]"))
    n9 = n8.add("alpha", style='bold yellow on blue', expanded=False, highlight=True)
    n10 = n9.add(Text.from_markup("[b]x[/b] y [green]z[/green]"))
    n11 = n9.add("a\nb\nc", guide_style='bold red')
    n12 = n9.add("a long label that is meant to wrap when the available width gets small enough", style='underline', guide_style='on yellow')
    n13 = n9.add("a long label that is meant to wrap when the available width gets small enough", style='italic cyan')
    n14 = n8.add("[red]red[/red] [u]under[/u]", guide_style='bold red')
    n15 = n14.add("é́ combining")
    n16 = n14.add("a long label that is meant to wrap when the available width gets small enough", style='underline', highlight=True)
    c.print(t)
run('main', scn)
flush(c, 'main')
