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
c = mk(width=80, color=None, legacy_windows=True, record=True)
def scn():
    t = Tree(Text("styled", style="magenta"), style='italic cyan', expanded=False)
    n1 = t.add("[b]bold[/b] and [i]italic[/i]")
    n2 = n1.add("a\nb\nc", guide_style='uu green')
    n3 = n2.add("日本語のラベル")
    n4 = n3.add(Panel("boxed", expand=False), expanded=False)
    n5 = n3.add("two\nlines", style='underline')
    n6 = n1.add(":file_folder: folder")
    n7 = n6.add("é́ combining", guide_style='underline')
    n8 = n7.add("a\nb\nc", style='reverse', guide_style='blue')
    n9 = n6.add(":file_folder: folder", guide_style='on yellow')
    n10 = n9.add("a long label that is meant to wrap when the available width gets small enough", expanded=False, highlight=True)
    n11 = n9.add("日本語のラベル", style='italic cyan', guide_style='on yellow', highlight=True)
    n12 = n9.add(JSON('{"k": [1, 2]}'), style='green', guide_style='bold on white')
    n13 = n9.add("beta gamma")
    n14 = n6.add("a long label that is meant to wrap when the available width gets small enough", style='italic cyan', highlight=True)
    n15 = n14.add(Panel("boxed", expand=False), guide_style='bold', highlight=True)
    n16 = n14.add("[red]red[/red] [u]under[/u]", style='on red', highlight=True)
    n17 = n6.add(Text.from_markup("[b]x[/b] y [green]z[/green]"), highlight=True)
    n18 = n17.add("é́ combining", expanded=False)
    n19 = n17.add(Panel("boxed", expand=False), guide_style='blue')
    n20 = n17.add("[b]bold[/b] and [i]italic[/i]", guide_style='underline')
    n21 = n1.add("[red]red[/red] [u]under[/u]", guide_style='bold red')
    n22 = n21.add("[red]red[/red] [u]under[/u]")
    n23 = n22.add(Text("styled", style="magenta"), style='green', guide_style='bold')
    n24 = n22.add(Pretty({"a": [1, 2]}))
    n25 = n22.add("beta gamma", style='bold yellow on blue', guide_style='italic magenta')
    n26 = n21.add(":file_folder: folder")
    n27 = n26.add(JSON('{"k": [1, 2]}'), style='dim', guide_style='bold')
    n28 = n26.add("é́ combining", style='reverse', guide_style='dim')
    n29 = n26.add("x" * 30, style='dim', expanded=False)
    n30 = n1.add("日本語のラベル", highlight=True)
    n31 = n30.add(Pretty({"a": [1, 2]}), guide_style='uu green')
    n32 = n31.add("x" * 30)
    n33 = n31.add("a\nb\nc", style='italic cyan')
    n34 = n31.add("[red]red[/red] [u]under[/u]", highlight=True)
    n35 = n31.add("a long label that is meant to wrap when the available width gets small enough", style='underline', expanded=False, highlight=True)
    n36 = n30.add(JSON('{"k": [1, 2]}'))
    n37 = n36.add("https://example.com/a/b 3.14 True None", highlight=True)
    n38 = n30.add("é́ combining")
    n39 = n38.add("[b]bold[/b] and [i]italic[/i]", guide_style='bold on white', expanded=False, highlight=True)
    n40 = n38.add("a\nb\nc", highlight=True)
    n41 = n38.add(Text.from_markup("[b]x[/b] y [green]z[/green]"), highlight=True)
    n42 = n38.add("alpha", guide_style='dim')
    n43 = t.add("[b]bold[/b] and [i]italic[/i]", highlight=True)
    n44 = n43.add("a\nb\nc", expanded=False)
    n45 = n44.add("a long label that is meant to wrap when the available width gets small enough")
    n46 = n45.add("x" * 30, expanded=False)
    n47 = n45.add("[red]red[/red] [u]under[/u]")
    n48 = t.add("two\nlines", guide_style='bold on white')
    tb = Table('k', 'tree'); tb.add_row('row', t); tb.add_row('x', 'y')
    c.print(tb)
run('main', scn)
flush(c, 'main')
exported(c, 'rec')
