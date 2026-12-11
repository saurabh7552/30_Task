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
c = mk(width=20, color='256', record=True)
obj = ({'k0': OrderedDict([('o0', [{'k0': set(), 'k1': 'text', 'k2': 2.5}, {'k0': set()}]), ('o1', {}), ('o2', {'k0': defaultdict(list, {'d0': [], 'd1': 1, 'd2': (), 'd3': None}), 'k1': NT(True, 2.5), 'k2': NT([], True)}), ('o3', [Ang(1, name=1), {0}, NT(None, b'bytes'), Ang((), name='a longer string value that is not so short')])]), 'k1': RR({'k0': '日本'}, key=NT(NT('a longer string value that is not so short', 1+2j), {'k0': ()}))}, set(),)
def scn():
    emit('pretty_repr', pretty_repr(obj, max_length=2, max_width=80))
run('main', scn)
flush(c, 'main')
exported(c, 'rec')
