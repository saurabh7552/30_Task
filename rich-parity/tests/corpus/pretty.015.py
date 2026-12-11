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
c = mk(width=100, color='standard', encoding='ascii')
obj = {'k0': defaultdict(list, {'d0': Auto(NT({'k0': set(), 'k1': 1, 'k2': b'bytes'}, {'k0': set(), 'k1': 1, 'k2': b'bytes'}), b=AT(x=RR('日本', key=True), y=defaultdict(list, {'d0': 'text', 'd1': (), 'd2': 'a longer string value that is not so short', 'd3': range(5)}))), 'd1': DC(a=2.5, b=OrderedDict([('o0', ())]), c=[Auto(Counter({'c0': 1}), b=Ang(1+2j, name=[]))]), 'd2': [Counter({'c0': 1, 'c1': 2, 'c2': 3}), AT(x=AT(x=2.5, y=2.5), y=[]), {'k0': RR(Plain(), key=()), 'k1': Ang(b'bytes', name='日本')}], 'd3': AT(x=((b'bytes', 1+2j, 1+2j,), {'k0': True, 'k1': ()}, AT(x='text', y=1+2j),), y=((b'bytes', 1+2j, 1+2j,), {'k0': True, 'k1': ()}, AT(x='text', y=1+2j),))}), 'k1': OrderedDict([('o0', AT(x={'k0': 2.5}, y=())), ('o1', Counter({'c0': 1, 'c1': 2, 'c2': 3, 'c3': 4}))]), 'k2': ('a longer string value that is not so short', DC(a=defaultdict(list, {'d0': {'k0': 2.5, 'k1': 'text', 'k2': []}}), b=Counter({'c0': 1, 'c1': 2, 'c2': 3, 'c3': 4}), c=[OrderedDict([('o0', {'k0': 1+2j, 'k1': 2.5, 'k2': range(5)}), ('o1', NT(set(), 1+2j)), ('o2', NT({}, 'text'))])]),), 'k3': Auto([{'k0': AT(x='a longer string value that is not so short', y='a longer string value that is not so short'), 'k1': deque([[], None, 1]), 'k2': defaultdict(list, {'d0': ()})}, [defaultdict(list, {'d0': 1+2j, 'd1': {}}), set()], [AT(x=1+2j, y=None)]], b=[{'k0': AT(x='a longer string value that is not so short', y='a longer string value that is not so short'), 'k1': deque([[], None, 1]), 'k2': defaultdict(list, {'d0': ()})}, [defaultdict(list, {'d0': 1+2j, 'd1': {}}), set()], [AT(x=1+2j, y=None)]])}
def scn():
    c.print(Pretty(obj, max_depth=2))
run('main', scn)
flush(c, 'main')
