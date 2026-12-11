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
c = mk(width=80, color='256', encoding='ascii')
def scn():
    obj = (RR(Ang(OrderedDict([('o0', Plain()), ('o1', b'bytes')]), name=OrderedDict([('o0', Plain()), ('o1', b'bytes')])), key={'k0': {'k0': range(5), 'k1': Plain(), 'k2': '日本'}, 'k1': (1, range(5), 1,)}), 2.5,)
    t = Tree('objects', hide_root=False, guide_style='dim')
    t.add(Pretty(obj, max_depth=1))
    t.add(Pretty(obj, max_depth=2, expand_all=True))
    c.print(t)
run('main', scn)
flush(c, 'main')
