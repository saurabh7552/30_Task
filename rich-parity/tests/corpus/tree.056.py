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
c = mk(width=80, color='standard')
def scn():
    t = Tree(Panel("boxed", expand=False), guide_style='italic magenta')
    n1 = t.add("beta gamma", guide_style='blue', highlight=True)
    n2 = n1.add("[b]bold[/b] and [i]italic[/i]", style='dim', expanded=False)
    n3 = n2.add("日本語のラベル", highlight=True)
    n4 = n2.add(Panel("boxed", expand=False))
    n5 = n2.add("日本語のラベル")
    n6 = n2.add("a\nb\nc", style='underline')
    c.print(t)
run('main', scn)
flush(c, 'main')
