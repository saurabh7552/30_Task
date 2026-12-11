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
c = mk(width=60, color='standard')
def scn():
    t = Tree(Pretty({"a": [1, 2]}), guide_style='blue', highlight=True, hide_root=False)
    n1 = t.add("日本語のラベル")
    n2 = t.add("[b]bold[/b] and [i]italic[/i]", guide_style='underline')
    n3 = n2.add("root", style='reverse', highlight=True)
    c.print(t)
run('main', scn)
flush(c, 'main')
