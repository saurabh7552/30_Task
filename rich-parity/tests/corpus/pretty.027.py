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
c = mk(width=40, color=None)
obj = Ang({'k0': RR([set(), [deque([1+2j, 2.5]), {'k0': '日本', 'k1': (), 'k2': set(), 'k3': 1+2j}, ['a longer string value that is not so short', b'bytes', True, True], b'bytes']], key=defaultdict(list, {'d0': None, 'd1': Auto(set(), b={'k0': True, 'k1': 1+2j, 'k2': {}}), 'd2': {'k0': {'k0': True}, 'k1': NT(Plain(), True)}, 'd3': deque([True, AT(x={}, y={})])})), 'k1': NT({0, 1, 2, 3}, AT(x=Auto([set()], b=[set()]), y=Ang(RR((), key=set()), name=Auto(set(), b=set()))))}, name=NT({'k0': Counter({'c0': 1})}, [[deque([defaultdict(list, {'d0': 'a longer string value that is not so short', 'd1': Plain(), 'd2': None}), DC(a=Plain(), b=[], c=[[], range(5)]), AT(x='日本', y=1), OrderedDict([('o0', Plain()), ('o1', '日本'), ('o2', Plain())])]), deque([Plain(), Auto(range(5), b='text'), 'a longer string value that is not so short', {'k0': {}, 'k1': '日本', 'k2': Plain()}])], defaultdict(list, {'d0': DC(a={'k0': 2.5, 'k1': set(), 'k2': Plain()}, b=Counter({'c0': 1, 'c1': 2, 'c2': 3}), c=[{'k0': '日本', 'k1': {}}]), 'd1': [Counter({'c0': 1, 'c1': 2, 'c2': 3}), {0, 1, 2, 3}, {'k0': set(), 'k1': '日本', 'k2': True}, OrderedDict([('o0', None), ('o1', 'text'), ('o2', '日本'), ('o3', [])])]}), 1, Auto(NT([{}, Plain()], DC(a=1, b=1, c=[])), b=1)]))
def scn():
    c.print(Pretty(obj, max_depth=4, expand_all=True, indent_guides=True))
run('main', scn)
flush(c, 'main')
