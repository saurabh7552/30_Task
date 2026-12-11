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
c = mk(width=24, color='256', record=True)
def scn():
    t = Tree("😀 emoji label", guide_style='dim', expanded=False, hide_root=True)
    n1 = t.add("a\nb\nc")
    n2 = n1.add(":file_folder: folder", guide_style='on yellow')
    n3 = n2.add(Pretty({"a": [1, 2]}), style='underline')
    n4 = n2.add("a\nb\nc", style='underline')
    n5 = n2.add("tab\tchar")
    n6 = n1.add("[red]red[/red] [u]under[/u]")
    n7 = n6.add(Pretty({"a": [1, 2]}), style='on red', guide_style='blue')
    n8 = n6.add("[red]red[/red] [u]under[/u]", style='dim', guide_style='italic magenta')
    n9 = n1.add("a long label that is meant to wrap when the available width gets small enough")
    n10 = n9.add("a long label that is meant to wrap when the available width gets small enough", highlight=True)
    n11 = n9.add(Text("styled", style="magenta"), guide_style='blue')
    n12 = n9.add("beta gamma")
    n13 = n1.add("x" * 30)
    n14 = n13.add(Text.from_markup("[b]x[/b] y [green]z[/green]"))
    n15 = n13.add("root", guide_style='bold on white')
    n16 = n13.add("https://example.com/a/b 3.14 True None", guide_style='uu green', highlight=True)
    n17 = t.add("x" * 30)
    n18 = n17.add(Panel("boxed", expand=False), guide_style='uu green')
    n19 = n17.add(JSON('{"k": [1, 2]}'), highlight=True)
    n20 = n19.add(Text("styled", style="magenta"))
    c.print(t)
    m = Measurement.get(c, c.options, t)
    emit('measure', tuple(m))
run('main', scn)
flush(c, 'main')
exported(c, 'rec')
