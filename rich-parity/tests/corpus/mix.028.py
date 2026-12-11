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
c = mk(width=60, color=None)
def scn():
    obj = deque([Auto('a longer string value that is not so short', b=1), DC(a=(), b=(), c=[]), True])
    t = Tree('objects', hide_root=False, guide_style='dim')
    t.add(Pretty(obj, max_depth=2))
    t.add(Pretty(obj, max_depth=3, expand_all=True))
    c.print(t)
run('main', scn)
flush(c, 'main')
