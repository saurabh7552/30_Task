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
    t = Tree("a long label that is meant to wrap when the available width gets small enough", hide_root=True)
    n1 = t.add(Text("styled", style="magenta"), style='italic cyan')
    n2 = n1.add(Text("styled", style="magenta"), style='reverse')
    n3 = n1.add(Pretty({"a": [1, 2]}), guide_style='uu green')
    n4 = n3.add(":file_folder: folder", guide_style='dim', expanded=False)
    n5 = n3.add("root", guide_style='italic magenta')
    n6 = n5.add("root")
    n7 = n5.add("https://example.com/a/b 3.14 True None", guide_style='bold on white')
    n8 = n3.add("😀 emoji label", expanded=False)
    n9 = n8.add("alpha")
    n10 = n8.add("two\nlines", style='green')
    n11 = t.add(Panel("boxed", expand=False), style='green')
    tb = Table('k', 'tree'); tb.add_row('row', t); tb.add_row('x', 'y')
    c.print(tb)
run('main', scn)
flush(c, 'main')
