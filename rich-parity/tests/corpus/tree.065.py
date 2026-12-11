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
c = mk(width=16, color='256')
def scn():
    t = Tree("root")
    n1 = t.add("two\nlines", guide_style='bold red')
    n2 = n1.add("é́ combining", style='underline', guide_style='on yellow')
    n3 = n2.add(JSON('{"k": [1, 2]}'))
    n4 = n1.add(Text("styled", style="magenta"))
    n5 = n4.add("a long label that is meant to wrap when the available width gets small enough")
    n6 = n4.add(Pretty({"a": [1, 2]}), style='bold yellow on blue')
    n7 = t.add("https://example.com/a/b 3.14 True None", highlight=True)
    n8 = n7.add(Text.from_markup("[b]x[/b] y [green]z[/green]"))
    n9 = n8.add(":file_folder: folder", style='dim')
    c.print(Panel(t, title='tree'))
run('main', scn)
flush(c, 'main')
