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
    t = Tree(Text.from_markup("[b]x[/b] y [green]z[/green]"), guide_style='bold on white', hide_root=True)
    n1 = t.add(JSON('{"k": [1, 2]}'))
    n2 = n1.add("tab\tchar")
    n3 = n1.add(":file_folder: folder", highlight=True)
    n4 = n3.add("two\nlines", guide_style='dim')
    n5 = n3.add("beta gamma", style='underline', guide_style='bold on white')
    n6 = n3.add("[b]bold[/b] and [i]italic[/i]")
    n7 = t.add(JSON('{"k": [1, 2]}'), highlight=True)
    n8 = n7.add(Text("styled", style="magenta"))
    n9 = n8.add("root", style='reverse')
    n10 = n8.add(":file_folder: folder", style='italic cyan')
    n11 = n8.add(Pretty({"a": [1, 2]}), style='bold yellow on blue')
    n12 = n7.add("beta gamma", style='italic cyan', guide_style='bold', expanded=False)
    n13 = n12.add("two\nlines", style='green', guide_style='bold red', expanded=False)
    n14 = n12.add("[b]bold[/b] and [i]italic[/i]")
    n15 = n7.add("root")
    n16 = n15.add("https://example.com/a/b 3.14 True None", guide_style='bold on white')
    n17 = n7.add("two\nlines", guide_style='bold on white')
    n18 = n17.add("😀 emoji label")
    n19 = n17.add("beta gamma", style='bold')
    n20 = n17.add(JSON('{"k": [1, 2]}'), style='green', highlight=True)
    n21 = t.add("tab\tchar", style='underline', guide_style='blue')
    n22 = n21.add(Text("styled", style="magenta"), style='underline', expanded=False)
    n23 = n22.add(Panel("boxed", expand=False), highlight=True)
    n24 = n22.add("😀 emoji label", guide_style='underline')
    n25 = n22.add("[b]bold[/b] and [i]italic[/i]")
    n26 = n22.add("日本語のラベル", guide_style='bold')
    c.print(t)
run('main', scn)
flush(c, 'main')
