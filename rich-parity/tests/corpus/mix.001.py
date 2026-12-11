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
c = mk(width=80, color='truecolor')
def scn():
    obj = AT(x=Auto(Auto(Counter({'c0': 1, 'c1': 2, 'c2': 3}), b=deque(['text'])), b=Ang({'k0': set(), 'k1': Plain(), 'k2': True, 'k3': set()}, name='text')), y=1)
    t = Tree('objects', hide_root=False, guide_style='dim')
    t.add(Pretty(obj, max_depth=1))
    t.add(Pretty(obj, max_depth=3, expand_all=True))
    c.print(t)
run('main', scn)
flush(c, 'main')
