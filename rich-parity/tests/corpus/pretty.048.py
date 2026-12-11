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
obj = OrderedDict([('o0', {0, 1, 2}), ('o1', DC(a=DC(a={}, b={}, c=[]), b=NT((True, Auto(OrderedDict([('o0', 'text'), ('o1', 1+2j), ('o2', 2.5)]), b=NT(2.5, {})),), deque([OrderedDict([('o0', 1), ('o1', [[], 1, True]), ('o2', True)])])), c=[[{'k0': {'k0': Ang(None, name=1+2j), 'k1': defaultdict(list, {'d0': 'a longer string value that is not so short', 'd1': 1+2j})}, 'k1': [RR(b'bytes', key='a longer string value that is not so short'), [b'bytes', set()], ['text', '日本', '日本', ()]], 'k2': Ang([range(5)], name=Ang(2.5, name=2.5)), 'k3': NT(set(), [set(), {}, [], None])}, {'k0': ['a longer string value that is not so short', None, '日本'], 'k1': Auto(defaultdict(list, {'d0': 1+2j, 'd1': set()}), b=DC(a=(), b=(), c=[])), 'k2': [{0, 1, 2}]}]])), ('o2', {'k0': {'k0': {'k0': (), 'k1': Auto((), b=()), 'k2': DC(a=([], b'bytes', '日本',), b={0, 1, 2}, c=[defaultdict(list, {'d0': 'text', 'd1': 'a longer string value that is not so short'}), RR(set(), key=set())])}, 'k1': {'k0': set()}, 'k2': None, 'k3': [Counter({'c0': 1, 'c1': 2, 'c2': 3}), {'k0': range(5), 'k1': {0, 1, 2, 3}, 'k2': OrderedDict([('o0', 1+2j), ('o1', {}), ('o2', 'a longer string value that is not so short')]), 'k3': 'a longer string value that is not so short'}, RR({'k0': 1, 'k1': {}, 'k2': 'a longer string value that is not so short'}, key={'k0': 1, 'k1': {}, 'k2': 'a longer string value that is not so short'})]}, 'k1': AT(x='日本', y='日本'), 'k2': AT(x=Auto(Ang({'k0': True, 'k1': True, 'k2': None}, name={'k0': True, 'k1': True, 'k2': None}), b=1+2j), y=Auto(RR(Auto({}, b='text'), key=DC(a=set(), b=set(), c=[])), b={0}))}), ('o3', Ang(None, name=deque(['a longer string value that is not so short'])))])
def scn():
    emit('pretty_repr', pretty_repr(obj, max_depth=4, expand_all=True, max_width=40))
run('main', scn)
flush(c, 'main')
