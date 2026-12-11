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
c = mk(width=24, color='256', encoding='ascii', legacy_windows=True)
def scn():
    t = Tree(":file_folder: folder", style='reverse')
    n1 = t.add("root")
    n2 = n1.add(":file_folder: folder", guide_style='bold')
    n3 = n2.add("https://example.com/a/b 3.14 True None", highlight=True)
    n4 = n3.add("a long label that is meant to wrap when the available width gets small enough", guide_style='underline', highlight=True)
    n5 = n3.add("日本語のラベル")
    n6 = n3.add("two\nlines", highlight=True)
    n7 = n3.add("日本語のラベル", style='bold')
    n8 = n2.add("é́ combining")
    n9 = n2.add("beta gamma", guide_style='bold', expanded=False)
    n10 = n9.add(Pretty({"a": [1, 2]}), style='bold', guide_style='bold on white', highlight=True)
    n11 = n9.add("https://example.com/a/b 3.14 True None", style='bold yellow on blue', guide_style='italic magenta', expanded=False)
    n12 = n9.add("😀 emoji label")
    n13 = n9.add("é́ combining", expanded=False, highlight=True)
    n14 = n1.add("日本語のラベル")
    n15 = n14.add("[red]red[/red] [u]under[/u]", style='on red', guide_style='blue', expanded=False, highlight=True)
    n16 = n15.add("tab\tchar", guide_style='underline')
    n17 = n15.add("[red]red[/red] [u]under[/u]", highlight=True)
    n18 = n15.add("root")
    n19 = n14.add("two\nlines", guide_style='dim')
    n20 = n19.add(Pretty({"a": [1, 2]}), style='reverse', guide_style='on yellow', highlight=True)
    n21 = n19.add("[red]red[/red] [u]under[/u]", guide_style='bold red', highlight=True)
    n22 = n19.add("https://example.com/a/b 3.14 True None", style='italic cyan', guide_style='dim')
    n23 = n19.add("alpha", guide_style='blue', highlight=True)
    n24 = n14.add(JSON('{"k": [1, 2]}'), style='reverse')
    n25 = n24.add("https://example.com/a/b 3.14 True None", style='bold', expanded=False)
    n26 = n24.add("root", guide_style='dim')
    n27 = n24.add("a\nb\nc")
    n28 = n14.add("x" * 30, highlight=True)
    n29 = n28.add(":file_folder: folder", highlight=True)
    n30 = n28.add(Panel("boxed", expand=False), highlight=True)
    n31 = n1.add("x" * 30)
    n32 = n31.add("a\nb\nc", style='italic cyan')
    n33 = n32.add("😀 emoji label", style='reverse', highlight=True)
    n34 = n32.add("😀 emoji label", guide_style='on yellow', expanded=False)
    n35 = n32.add("tab\tchar", guide_style='on yellow', expanded=False)
    n36 = n32.add(JSON('{"k": [1, 2]}'), guide_style='underline')
    n37 = n1.add("x" * 30, guide_style='uu green')
    n38 = n37.add("tab\tchar", highlight=True)
    n39 = n38.add("https://example.com/a/b 3.14 True None")
    n40 = n38.add("a long label that is meant to wrap when the available width gets small enough", guide_style='underline')
    n41 = n37.add(Text.from_markup("[b]x[/b] y [green]z[/green]"), highlight=True)
    n42 = n41.add("root")
    n43 = n41.add("😀 emoji label", style='bold')
    c.print(t)
run('main', scn)
flush(c, 'main')
