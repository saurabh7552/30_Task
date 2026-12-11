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
c = mk(width=60, color='256')
obj = DC(a=AT(x=OrderedDict([('o0', (defaultdict(list, {'d0': []}), {'k0': True, 'k1': 1+2j, 'k2': '日本', 'k3': range(5)},)), ('o1', Counter({'c0': 1})), ('o2', RR(defaultdict(list, {'d0': 'text', 'd1': [], 'd2': Plain(), 'd3': Plain()}), key=defaultdict(list, {'d0': 'text', 'd1': [], 'd2': Plain(), 'd3': Plain()})))]), y=OrderedDict([('o0', (defaultdict(list, {'d0': []}), {'k0': True, 'k1': 1+2j, 'k2': '日本', 'k3': range(5)},)), ('o1', Counter({'c0': 1})), ('o2', RR(defaultdict(list, {'d0': 'text', 'd1': [], 'd2': Plain(), 'd3': Plain()}), key=defaultdict(list, {'d0': 'text', 'd1': [], 'd2': Plain(), 'd3': Plain()})))])), b=DC(a=DC(a=NT(defaultdict(list, {'d0': None, 'd1': [], 'd2': True, 'd3': 1+2j}), {'k0': 2.5, 'k1': True, 'k2': 1, 'k3': 'a longer string value that is not so short'}), b={0, 1}, c=[]), b=DC(a=NT(defaultdict(list, {'d0': None, 'd1': [], 'd2': True, 'd3': 1+2j}), {'k0': 2.5, 'k1': True, 'k2': 1, 'k3': 'a longer string value that is not so short'}), b={0, 1}, c=[]), c=[]), c=[{'k0': ([Counter({'c0': 1, 'c1': 2, 'c2': 3, 'c3': 4}), Auto(1+2j, b=b'bytes'), deque(['日本', set(), None])],)}])
def scn():
    emit('pretty_repr', pretty_repr(obj, max_depth=3, expand_all=True, max_width=20))
run('main', scn)
flush(c, 'main')
