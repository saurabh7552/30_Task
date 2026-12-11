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
c = mk(width=40, color=None, encoding='ascii', record=True)
def scn():
    t = Tree(Pretty({"a": [1, 2]}), style='dim', expanded=False)
    t.add("日本語のラベル")
    t.add("[b]bold[/b] and [i]italic[/i]", style='green')
    c.print(t)
run('main', scn)
flush(c, 'main')
exported(c, 'rec')
