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
c = mk(width=30, color=None)
def scn():
    t = Tree("https://example.com/a/b 3.14 True None", style='dim', hide_root=True)
    n1 = t.add(JSON('{"k": [1, 2]}'), highlight=True)
    n2 = t.add("[red]red[/red] [u]under[/u]", guide_style='bold', highlight=True)
    n3 = n2.add(":file_folder: folder", expanded=False)
    n4 = n3.add("alpha", guide_style='bold on white')
    n5 = n3.add(":file_folder: folder")
    n6 = n3.add(Text.from_markup("[b]x[/b] y [green]z[/green]"))
    n7 = n3.add("é́ combining", style='bold yellow on blue', guide_style='italic magenta')
    c.print(t)
run('main', scn)
flush(c, 'main')
