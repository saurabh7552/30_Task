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
c = mk(width=30, color='256')
def scn():
    t = Tree(Pretty({"a": [1, 2]}), style='underline', hide_root=True)
    n1 = t.add("[red]red[/red] [u]under[/u]", style='dim')
    n2 = n1.add(JSON('{"k": [1, 2]}'))
    n3 = n2.add(Text("styled", style="magenta"), style='green', guide_style='bold on white')
    n4 = n2.add("https://example.com/a/b 3.14 True None", guide_style='bold', highlight=True)
    n5 = n1.add("a long label that is meant to wrap when the available width gets small enough", style='dim')
    n6 = n1.add(Text.from_markup("[b]x[/b] y [green]z[/green]"), style='reverse', highlight=True)
    n7 = n6.add("[red]red[/red] [u]under[/u]", style='underline', highlight=True)
    n8 = t.add("beta gamma", expanded=False, highlight=True)
    n9 = t.add("alpha")
    n10 = n9.add("tab\tchar", highlight=True)
    n11 = n10.add("tab\tchar", guide_style='uu green', highlight=True)
    n12 = n9.add(Text("styled", style="magenta"))
    n13 = n9.add("[b]bold[/b] and [i]italic[/i]", guide_style='on yellow')
    n14 = n13.add("[b]bold[/b] and [i]italic[/i]", expanded=False, highlight=True)
    n15 = n13.add("日本語のラベル", style='reverse', guide_style='bold red')
    n16 = n13.add(Text("styled", style="magenta"), guide_style='on yellow', expanded=False)
    n17 = n13.add("alpha", guide_style='dim')
    c.print(t)
    m = Measurement.get(c, c.options, t)
    emit('measure', tuple(m))
run('main', scn)
flush(c, 'main')
