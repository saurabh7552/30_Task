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
c = mk(width=30, color='truecolor')
def scn():
    obj = [[[[{}, 1, Plain(), 'a longer string value that is not so short']]], Auto({'k0': DC(a=[], b={}, c=[]), 'k1': {'k0': Plain(), 'k1': 1, 'k2': ()}, 'k2': DC(a=1, b=None, c=['a longer string value that is not so short'])}, b=NT({'k0': 'a longer string value that is not so short', 'k1': '日本', 'k2': set(), 'k3': 'a longer string value that is not so short'}, {0, 1, 2}))]
    t = Tree('objects', hide_root=True, guide_style='dim')
    t.add(Pretty(obj, max_depth=1))
    t.add(Pretty(obj, max_depth=3, expand_all=True))
    c.print(t)
run('main', scn)
flush(c, 'main')
