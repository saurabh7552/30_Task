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
c = mk(width=30, color=None)
obj = [deque([defaultdict(list, {'d0': {'k0': Ang(defaultdict(list, {'d0': '日本', 'd1': True, 'd2': range(5)}), name=defaultdict(list, {'d0': '日本', 'd1': True, 'd2': range(5)})), 'k1': OrderedDict([('o0', {'k0': range(5), 'k1': b'bytes', 'k2': Plain()}), ('o1', 1+2j), ('o2', b'bytes'), ('o3', set())]), 'k2': {0}}, 'd1': {'k0': {'k0': 1+2j, 'k1': 2.5, 'k2': {'k0': {}, 'k1': 2.5, 'k2': Plain()}}, 'k1': OrderedDict([('o0', Ang(1, name=1)), ('o1', AT(x='text', y=True)), ('o2', {'k0': set(), 'k1': [], 'k2': ()})])}, 'd2': {'k0': RR(RR(set(), key=1+2j), key=RR(set(), key=1+2j))}}), {'k0': RR(deque([defaultdict(list, {'d0': 1, 'd1': set(), 'd2': range(5)}), [1, set(), None, 1], 'text']), key={'k0': (True,), 'k1': deque([(), b'bytes', 'a longer string value that is not so short', 'a longer string value that is not so short']), 'k2': OrderedDict([('o0', []), ('o1', '日本'), ('o2', '日本')])})}, defaultdict(list, {'d0': RR([NT('日本', range(5)), deque([None, True, None, None]), 1+2j], key={0, 1, 2}), 'd1': {'k0': {0, 1, 2}, 'k1': Auto([None, b'bytes', b'bytes'], b={'k0': {}, 'k1': 2.5}), 'k2': {}}, 'd2': Counter({'c0': 1, 'c1': 2})})]), Auto(DC(a=NT(Ang(OrderedDict([('o0', set())]), name=OrderedDict([('o0', set())])), {'k0': [(), None, '日本'], 'k1': Auto({}, b={}), 'k2': NT({}, {})}), b=set(), c=[OrderedDict([('o0', deque([[set(), 1, ()], deque([2.5, 'a longer string value that is not so short']), 'a longer string value that is not so short'])), ('o1', Ang({}, name={'k0': set(), 'k1': set(), 'k2': range(5)})), ('o2', True), ('o3', {'k0': {'k0': None}})])]), b=Counter({'c0': 1, 'c1': 2, 'c2': 3})), Auto({0, 1, 2}, b={'k0': DC(a=(), b=DC(a={}, b=('text', 1, 1,), c=[{'k0': {}, 'k1': 1+2j, 'k2': range(5)}]), c=[DC(a=Auto(range(5), b='日本'), b=Auto(range(5), b='日本'), c=[])])}), set()]
def scn():
    c.print(Pretty(obj, max_depth=2, max_length=2))
run('main', scn)
flush(c, 'main')
