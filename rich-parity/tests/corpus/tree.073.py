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
c = mk(width=30, color='truecolor', encoding='ascii', record=True)
def scn():
    t = Tree("a\nb\nc")
    n1 = t.add("two\nlines")
    n2 = n1.add("é́ combining")
    n3 = n2.add("https://example.com/a/b 3.14 True None")
    n4 = n2.add("é́ combining", highlight=True)
    n5 = n1.add("x" * 30, style='on red')
    n6 = n5.add("[b]bold[/b] and [i]italic[/i]")
    n7 = n5.add("alpha", guide_style='uu green')
    n8 = n1.add("日本語のラベル")
    n9 = n8.add("two\nlines", guide_style='uu green')
    n10 = n1.add("root", highlight=True)
    n11 = n10.add("a long label that is meant to wrap when the available width gets small enough", style='reverse')
    n12 = n10.add("root")
    n13 = t.add("tab\tchar", guide_style='bold on white')
    n14 = n13.add("tab\tchar", style='green', guide_style='blue')
    n15 = n14.add(Pretty({"a": [1, 2]}), guide_style='italic magenta')
    n16 = n14.add(Text.from_markup("[b]x[/b] y [green]z[/green]"), guide_style='bold')
    n17 = n14.add("beta gamma")
    n18 = n13.add("a\nb\nc", highlight=True)
    n19 = n18.add("a\nb\nc", guide_style='bold red')
    n20 = n18.add("😀 emoji label", guide_style='bold red')
    n21 = n13.add("[red]red[/red] [u]under[/u]", guide_style='uu green')
    n22 = n21.add(Panel("boxed", expand=False))
    n23 = n13.add("beta gamma")
    n24 = n23.add("tab\tchar", style='bold')
    n25 = n23.add(":file_folder: folder", style='reverse', guide_style='uu green')
    c.print(t)
run('main', scn)
flush(c, 'main')
exported(c, 'rec')
