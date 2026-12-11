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
c = mk(width=16, color='256', encoding='ascii')
def scn():
    t = Tree(Panel("boxed", expand=False), style='on red', guide_style='dim', hide_root=False)
    n1 = t.add("beta gamma", style='green', guide_style='bold on white')
    n2 = n1.add("a\nb\nc")
    n3 = n1.add("[b]bold[/b] and [i]italic[/i]")
    n4 = t.add("beta gamma", style='bold yellow on blue', guide_style='blue', highlight=True)
    n5 = n4.add("root", style='italic cyan', highlight=True)
    n6 = t.add("é́ combining", style='dim')
    n7 = n6.add(Panel("boxed", expand=False), expanded=False)
    c.print(Panel(t, title='tree'))
run('main', scn)
flush(c, 'main')
