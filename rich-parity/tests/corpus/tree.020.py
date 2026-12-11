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
c = mk(width=40, color='256', encoding='ascii')
def scn():
    t = Tree(Text.from_markup("[b]x[/b] y [green]z[/green]"), guide_style='underline', hide_root=False)
    n1 = t.add("two\nlines", style='bold yellow on blue', expanded=False)
    n2 = n1.add(Pretty({"a": [1, 2]}))
    n3 = n2.add(":file_folder: folder", style='bold', guide_style='uu green')
    n4 = n2.add(Text.from_markup("[b]x[/b] y [green]z[/green]"), expanded=False)
    n5 = n1.add("é́ combining", highlight=True)
    n6 = n5.add("a\nb\nc", style='reverse')
    n7 = n5.add("é́ combining", expanded=False)
    n8 = n1.add("tab\tchar", highlight=True)
    n9 = n8.add("https://example.com/a/b 3.14 True None", expanded=False)
    n10 = n8.add("😀 emoji label", highlight=True)
    n11 = n1.add("two\nlines", style='reverse', guide_style='blue', highlight=True)
    n12 = n11.add(Pretty({"a": [1, 2]}), style='dim')
    n13 = t.add(":file_folder: folder")
    n14 = n13.add("https://example.com/a/b 3.14 True None", guide_style='blue')
    n15 = n14.add(":file_folder: folder", guide_style='bold on white')
    n16 = n14.add("é́ combining")
    n17 = n13.add("root")
    c.print(t)
run('main', scn)
flush(c, 'main')
