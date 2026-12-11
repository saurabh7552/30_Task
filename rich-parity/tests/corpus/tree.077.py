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
c = mk(width=30, color='truecolor')
def scn():
    t = Tree("[red]red[/red] [u]under[/u]", style='italic cyan', hide_root=True)
    n1 = t.add("x" * 30, guide_style='bold', highlight=True)
    n2 = n1.add("root", style='green', guide_style='blue')
    n3 = n2.add(Pretty({"a": [1, 2]}))
    n4 = n3.add("é́ combining", style='underline', guide_style='on yellow')
    n5 = n3.add("[red]red[/red] [u]under[/u]")
    n6 = n1.add("日本語のラベル")
    n7 = n6.add("https://example.com/a/b 3.14 True None")
    n8 = n7.add(Text("styled", style="magenta"), style='bold', guide_style='blue', expanded=False)
    n9 = n7.add(":file_folder: folder")
    n10 = n6.add("é́ combining", style='bold')
    n11 = n10.add("a long label that is meant to wrap when the available width gets small enough", style='on red', guide_style='uu green')
    n12 = n10.add("é́ combining", style='underline', guide_style='dim')
    n13 = t.add(Text("styled", style="magenta"))
    n14 = t.add("beta gamma", expanded=False)
    n15 = n14.add("a long label that is meant to wrap when the available width gets small enough", highlight=True)
    n16 = n15.add("é́ combining", guide_style='blue')
    n17 = n16.add("tab\tchar", style='on red')
    n18 = n15.add("root", style='reverse')
    n19 = n18.add("alpha", style='italic cyan')
    n20 = n15.add("[b]bold[/b] and [i]italic[/i]", guide_style='underline')
    n21 = n20.add("日本語のラベル", style='reverse', guide_style='bold')
    n22 = n20.add("[b]bold[/b] and [i]italic[/i]")
    n23 = n20.add("日本語のラベル", guide_style='uu green')
    n24 = n20.add(Text.from_markup("[b]x[/b] y [green]z[/green]"), expanded=False)
    c.print(Group('before', t, 'after'))
run('main', scn)
flush(c, 'main')
