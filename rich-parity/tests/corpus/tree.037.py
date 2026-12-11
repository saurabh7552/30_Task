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
c = mk(width=60, color='truecolor', record=True)
def scn():
    t = Tree("https://example.com/a/b 3.14 True None", expanded=False)
    n1 = t.add("two\nlines", guide_style='uu green')
    n2 = n1.add("alpha", style='italic cyan')
    n3 = n2.add("beta gamma", style='on red')
    n4 = n2.add("[red]red[/red] [u]under[/u]", guide_style='on yellow')
    n5 = n2.add(JSON('{"k": [1, 2]}'))
    n6 = t.add("日本語のラベル")
    n7 = n6.add("alpha", style='underline')
    n8 = n7.add("alpha", guide_style='dim', highlight=True)
    n9 = n7.add("root", guide_style='bold', expanded=False)
    n10 = n7.add("root")
    n11 = n6.add("alpha")
    n12 = n11.add("two\nlines", style='bold', expanded=False, highlight=True)
    n13 = n6.add("beta gamma", expanded=False, highlight=True)
    n14 = n13.add("a\nb\nc", style='dim', highlight=True)
    n15 = n13.add(JSON('{"k": [1, 2]}'), guide_style='bold')
    n16 = n6.add("é́ combining")
    n17 = n16.add("two\nlines", expanded=False)
    n18 = t.add(Pretty({"a": [1, 2]}), highlight=True)
    n19 = n18.add("[b]bold[/b] and [i]italic[/i]")
    n20 = n19.add(":file_folder: folder", highlight=True)
    n21 = n19.add(Text.from_markup("[b]x[/b] y [green]z[/green]"), style='reverse')
    n22 = t.add(Pretty({"a": [1, 2]}), guide_style='italic magenta', highlight=True)
    n23 = n22.add(Text("styled", style="magenta"))
    n24 = n23.add("日本語のラベル", guide_style='dim')
    n25 = n23.add("[red]red[/red] [u]under[/u]")
    n26 = n22.add("https://example.com/a/b 3.14 True None", expanded=False)
    n27 = n26.add(JSON('{"k": [1, 2]}'))
    n28 = n22.add(":file_folder: folder", highlight=True)
    n29 = n28.add(JSON('{"k": [1, 2]}'), guide_style='blue')
    n30 = n28.add("[red]red[/red] [u]under[/u]", guide_style='on yellow', expanded=False)
    n31 = n28.add("https://example.com/a/b 3.14 True None")
    n32 = n28.add(":file_folder: folder")
    c.print(t)
run('main', scn)
flush(c, 'main')
exported(c, 'rec')
