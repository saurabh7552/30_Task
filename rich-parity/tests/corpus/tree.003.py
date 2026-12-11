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
    t = Tree(JSON('{"k": [1, 2]}'), style='green', guide_style='bold red', highlight=True)
    n1 = t.add("root", guide_style='bold on white')
    n2 = n1.add("😀 emoji label", expanded=False)
    n3 = n2.add(Text("styled", style="magenta"), style='bold yellow on blue')
    n4 = n2.add("https://example.com/a/b 3.14 True None", guide_style='bold on white')
    n5 = t.add("日本語のラベル", expanded=False)
    n6 = n5.add("x" * 30, guide_style='dim')
    n7 = n6.add(Pretty({"a": [1, 2]}), guide_style='italic magenta', highlight=True)
    n8 = n6.add(JSON('{"k": [1, 2]}'))
    n9 = n6.add("a\nb\nc", guide_style='underline')
    n10 = n6.add(Text.from_markup("[b]x[/b] y [green]z[/green]"), style='bold', expanded=False)
    n11 = n5.add(JSON('{"k": [1, 2]}'), style='underline', guide_style='bold red')
    n12 = n11.add("[red]red[/red] [u]under[/u]")
    n13 = n5.add("https://example.com/a/b 3.14 True None", guide_style='italic magenta')
    n14 = n13.add(JSON('{"k": [1, 2]}'))
    n15 = n13.add(JSON('{"k": [1, 2]}'), guide_style='blue')
    n16 = n5.add(Panel("boxed", expand=False), style='on red')
    n17 = n16.add("a\nb\nc", highlight=True)
    c.print(Group('before', t, 'after'))
run('main', scn)
flush(c, 'main')
