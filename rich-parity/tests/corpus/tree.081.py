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
    t = Tree(Text.from_markup("[b]x[/b] y [green]z[/green]"))
    n1 = t.add("é́ combining", guide_style='bold on white')
    n2 = n1.add("a\nb\nc")
    n3 = n2.add(":file_folder: folder", style='reverse', guide_style='uu green', highlight=True)
    n4 = n3.add("beta gamma", style='on red')
    n5 = n2.add("a\nb\nc")
    n6 = n5.add("😀 emoji label", guide_style='bold on white')
    n7 = n2.add("tab\tchar", guide_style='on yellow', expanded=False)
    n8 = n7.add(Text.from_markup("[b]x[/b] y [green]z[/green]"))
    n9 = n7.add("日本語のラベル")
    n10 = n7.add("x" * 30)
    n11 = n7.add(Panel("boxed", expand=False), style='on red')
    n12 = n2.add("x" * 30, highlight=True)
    n13 = n12.add(Panel("boxed", expand=False), highlight=True)
    n14 = n12.add("https://example.com/a/b 3.14 True None", guide_style='underline', expanded=False)
    n15 = t.add(":file_folder: folder")
    n16 = n15.add(Pretty({"a": [1, 2]}), style='on red')
    n17 = n16.add("a long label that is meant to wrap when the available width gets small enough", guide_style='bold red')
    n18 = n17.add(Text.from_markup("[b]x[/b] y [green]z[/green]"), style='dim')
    n19 = n15.add(Pretty({"a": [1, 2]}))
    n20 = n19.add(Text.from_markup("[b]x[/b] y [green]z[/green]"))
    n21 = n20.add(Text("styled", style="magenta"), guide_style='bold red')
    n22 = n20.add("a long label that is meant to wrap when the available width gets small enough", guide_style='dim')
    n23 = n20.add("x" * 30)
    n24 = n19.add(Panel("boxed", expand=False), guide_style='bold on white')
    n25 = n24.add(Panel("boxed", expand=False), style='dim')
    n26 = n24.add(Text("styled", style="magenta"))
    n27 = n15.add("root")
    n28 = n27.add(Panel("boxed", expand=False))
    n29 = n28.add("alpha", highlight=True)
    n30 = n28.add("[red]red[/red] [u]under[/u]", highlight=True)
    n31 = n28.add(JSON('{"k": [1, 2]}'), guide_style='blue')
    n32 = n27.add("alpha")
    n33 = n32.add(Text.from_markup("[b]x[/b] y [green]z[/green]"), guide_style='on yellow')
    n34 = n32.add(Panel("boxed", expand=False))
    n35 = n32.add("😀 emoji label", style='bold')
    n36 = n32.add("😀 emoji label")
    n37 = n27.add(Pretty({"a": [1, 2]}), guide_style='blue', highlight=True)
    n38 = n37.add("日本語のラベル", style='reverse')
    n39 = n27.add(Pretty({"a": [1, 2]}), style='on red', guide_style='on yellow')
    n40 = n39.add(Panel("boxed", expand=False), style='italic cyan')
    n41 = n15.add("😀 emoji label", highlight=True)
    n42 = n41.add("alpha")
    n43 = n42.add("😀 emoji label", guide_style='bold red')
    n44 = n42.add("é́ combining", highlight=True)
    n45 = n42.add(":file_folder: folder", style='bold yellow on blue', expanded=False)
    n46 = n41.add("tab\tchar", expanded=False)
    n47 = n46.add("a\nb\nc")
    c.print(t)
run('main', scn)
flush(c, 'main')
