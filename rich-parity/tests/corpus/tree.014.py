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
c = mk(width=40, color='256', encoding='ascii', record=True)
def scn():
    t = Tree("é́ combining")
    n1 = t.add("https://example.com/a/b 3.14 True None", guide_style='uu green', expanded=False)
    n2 = n1.add("https://example.com/a/b 3.14 True None")
    n3 = n1.add(Text.from_markup("[b]x[/b] y [green]z[/green]"), guide_style='blue', highlight=True)
    n4 = n3.add("root", guide_style='bold red', highlight=True)
    n5 = n3.add("x" * 30)
    c.print(Columns([t, 'beta', t]))
run('main', scn)
flush(c, 'main')
exported(c, 'rec')
