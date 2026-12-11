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
c = mk(width=30, color='256')
def scn():
    t = Tree("[b]bold[/b] and [i]italic[/i]", guide_style='on yellow', hide_root=True)
    n1 = t.add("tab\tchar", style='bold')
    n2 = n1.add("😀 emoji label")
    n3 = n2.add(":file_folder: folder", style='bold')
    n4 = n2.add("alpha")
    n5 = n2.add(":file_folder: folder", guide_style='bold')
    n6 = n1.add(JSON('{"k": [1, 2]}'))
    n7 = n1.add("two\nlines")
    n8 = t.add("two\nlines", guide_style='uu green', highlight=True)
    n9 = n8.add("two\nlines", style='bold yellow on blue', highlight=True)
    n10 = n9.add("tab\tchar", style='on red')
    n11 = n9.add(Panel("boxed", expand=False), style='reverse')
    n12 = n9.add("alpha", guide_style='on yellow')
    n13 = t.add(Text("styled", style="magenta"))
    n14 = n13.add("root", guide_style='bold on white', highlight=True)
    c.print(Panel(t, title='tree'))
run('main', scn)
flush(c, 'main')
