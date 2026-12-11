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
c = mk(width=24, color='truecolor')
def scn():
    t = Tree("x" * 30, hide_root=True)
    n1 = t.add("two\nlines", guide_style='bold')
    n2 = n1.add(Panel("boxed", expand=False), guide_style='dim')
    n3 = n2.add(Text.from_markup("[b]x[/b] y [green]z[/green]"), style='green', highlight=True)
    n4 = n3.add(Panel("boxed", expand=False))
    n5 = n3.add(Text("styled", style="magenta"), expanded=False, highlight=True)
    n6 = n3.add("😀 emoji label", guide_style='bold on white', expanded=False)
    n7 = t.add(Text("styled", style="magenta"), style='underline', expanded=False)
    n8 = n7.add(Text("styled", style="magenta"))
    n9 = n8.add("é́ combining", expanded=False)
    n10 = n9.add("root", guide_style='dim', highlight=True)
    n11 = n9.add(Pretty({"a": [1, 2]}), expanded=False)
    n12 = n9.add("tab\tchar")
    n13 = n7.add("[b]bold[/b] and [i]italic[/i]", style='on red', guide_style='underline', highlight=True)
    n14 = n13.add("x" * 30, guide_style='underline')
    n15 = n14.add(":file_folder: folder")
    n16 = n13.add("tab\tchar", style='italic cyan', expanded=False)
    n17 = n16.add(Panel("boxed", expand=False), style='bold yellow on blue')
    n18 = n16.add("tab\tchar", highlight=True)
    n19 = n13.add("日本語のラベル")
    n20 = n19.add("a long label that is meant to wrap when the available width gets small enough", style='bold yellow on blue', guide_style='on yellow')
    n21 = n13.add("root", style='dim', guide_style='bold red')
    n22 = n7.add("https://example.com/a/b 3.14 True None")
    n23 = n22.add(JSON('{"k": [1, 2]}'))
    n24 = n23.add("[red]red[/red] [u]under[/u]")
    n25 = n23.add("https://example.com/a/b 3.14 True None", highlight=True)
    n26 = n22.add("[b]bold[/b] and [i]italic[/i]", style='underline', guide_style='bold red')
    n27 = n26.add("tab\tchar", style='bold')
    n28 = n26.add("日本語のラベル", guide_style='uu green')
    c.print(Group('before', t, 'after'))
run('main', scn)
flush(c, 'main')
