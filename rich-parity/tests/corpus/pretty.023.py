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
c = mk(width=100, color='truecolor')
obj = DC(a=Counter({'c0': 1, 'c1': 2}), b=NT(OrderedDict([('o0', 1+2j), ('o1', Ang('text', name=1+2j)), ('o2', [set(), True])]), OrderedDict([('o0', 1+2j), ('o1', Ang('text', name=1+2j)), ('o2', [set(), True])])), c=[Counter({'c0': 1}), deque([{'k0': RR((), key=set()), 'k1': defaultdict(list, {'d0': Plain()})}, {'k0': defaultdict(list, {'d0': [], 'd1': ()}), 'k1': defaultdict(list, {'d0': b'bytes', 'd1': Plain(), 'd2': True})}])])
def scn():
    c.print(Pretty(obj, max_depth=3, indent_guides=True))
run('main', scn)
flush(c, 'main')
