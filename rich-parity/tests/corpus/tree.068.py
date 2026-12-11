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
c = mk(width=20, color='standard')
def scn():
    t = Tree(Text("styled", style="magenta"), style='underline')
    n1 = t.add("[red]red[/red] [u]under[/u]", highlight=True)
    n2 = n1.add("[red]red[/red] [u]under[/u]", guide_style='dim')
    n3 = n2.add("beta gamma", expanded=False)
    n4 = n2.add(JSON('{"k": [1, 2]}'), guide_style='bold')
    n5 = n1.add("beta gamma")
    n6 = n5.add(Pretty({"a": [1, 2]}))
    n7 = n5.add(Text.from_markup("[b]x[/b] y [green]z[/green]"), guide_style='blue')
    n8 = n5.add(Panel("boxed", expand=False), style='bold yellow on blue')
    n9 = n1.add(":file_folder: folder", guide_style='bold on white')
    n10 = n9.add(":file_folder: folder", guide_style='on yellow')
    n11 = n9.add(Text.from_markup("[b]x[/b] y [green]z[/green]"))
    n12 = n9.add("日本語のラベル", guide_style='blue')
    n13 = t.add("beta gamma", guide_style='on yellow')
    n14 = n13.add(Panel("boxed", expand=False), guide_style='on yellow')
    n15 = n14.add("beta gamma", guide_style='bold on white')
    n16 = n14.add("beta gamma", guide_style='bold')
    n17 = n14.add("😀 emoji label", style='reverse', expanded=False)
    n18 = t.add("beta gamma", highlight=True)
    n19 = n18.add("日本語のラベル", guide_style='bold')
    n20 = n19.add("two\nlines", style='italic cyan', guide_style='uu green', highlight=True)
    n21 = n19.add(Pretty({"a": [1, 2]}), highlight=True)
    n22 = n19.add(Text("styled", style="magenta"), highlight=True)
    n23 = n19.add("beta gamma", style='reverse', guide_style='underline', expanded=False)
    n24 = n18.add("beta gamma", style='underline', guide_style='underline')
    n25 = n24.add("beta gamma", guide_style='bold red')
    n26 = n24.add(Text("styled", style="magenta"), guide_style='bold red')
    n27 = t.add("https://example.com/a/b 3.14 True None", style='reverse', guide_style='italic magenta', highlight=True)
    c.print(Group('before', t, 'after'))
run('main', scn)
flush(c, 'main')
