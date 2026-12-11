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
c = mk(width=100, color=None)
obj = AT(x=Auto(1+2j, b=deque([{0, 1, 2}, Auto(({'k0': 'text'},), b=Auto({'k0': True, 'k1': b'bytes', 'k2': set()}, b=range(5)))])), y=[(NT({0, 1, 2}, Counter({'c0': 1})), ['text', DC(a=Ang((), name=()), b=Ang((), name=()), c=[]), {'k0': Auto('text', b=1), 'k1': NT(set(), range(5)), 'k2': defaultdict(list, {'d0': {}, 'd1': None, 'd2': Plain()})}, {'k0': OrderedDict([('o0', 'text'), ('o1', True), ('o2', 1+2j)]), 'k1': OrderedDict([('o0', 1), ('o1', {}), ('o2', '日本')]), 'k2': {0}}], {'k0': {'k0': {'k0': 1+2j, 'k1': set(), 'k2': 'text'}, 'k1': None}, 'k1': {'k0': '日本'}, 'k2': Counter({'c0': 1, 'c1': 2, 'c2': 3, 'c3': 4})}, ((), {'k0': {'k0': range(5), 'k1': 'text', 'k2': 2.5}, 'k1': 1, 'k2': ['a longer string value that is not so short', None]},),), (Counter({'c0': 1, 'c1': 2, 'c2': 3, 'c3': 4}), OrderedDict([('o0', ()), ('o1', RR({'k0': []}, key=NT(set(), None))), ('o2', defaultdict(list, {'d0': [range(5), {}], 'd1': DC(a='日本', b=True, c=[None, ()]), 'd2': Counter({'c0': 1, 'c1': 2, 'c2': 3})}))]), (Auto(defaultdict(list, {'d0': {}, 'd1': True}), b=defaultdict(list, {'d0': {}, 'd1': ()})), {0}, [deque([set(), (), None, b'bytes']), Counter({'c0': 1, 'c1': 2, 'c2': 3, 'c3': 4}), 'a longer string value that is not so short'],),), {'k0': [Counter({'c0': 1, 'c1': 2, 'c2': 3}), 2.5, {'k0': {}, 'k1': DC(a=(), b='text', c=[range(5)]), 'k2': OrderedDict([('o0', []), ('o1', Plain()), ('o2', Plain()), ('o3', 'a longer string value that is not so short')]), 'k3': Ang(set(), name='a longer string value that is not so short')}], 'k1': [{'k0': []}, AT(x=OrderedDict([('o0', set())]), y=OrderedDict([('o0', set())])), ({'k0': True, 'k1': 1+2j, 'k2': Plain()}, defaultdict(list, {'d0': range(5), 'd1': []}), [b'bytes', None],)], 'k2': {'k0': 'a longer string value that is not so short', 'k1': NT([(), set(), []], [(), set(), []])}}])
def scn():
    emit('pretty_repr', pretty_repr(obj, max_depth=0, max_width=80))
run('main', scn)
flush(c, 'main')
