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
obj = DC(a=AT(x=defaultdict(list, {'d0': defaultdict(list, {'d0': Counter({'c0': 1, 'c1': 2, 'c2': 3}), 'd1': AT(x=Ang(2.5, name='日本'), y=1), 'd2': 'a longer string value that is not so short'}), 'd1': Auto(AT(x=RR(2.5, key=range(5)), y=NT([], 'a longer string value that is not so short')), b=(DC(a=1+2j, b=True, c=[]), {'k0': (), 'k1': 1+2j, 'k2': b'bytes', 'k3': b'bytes'}, OrderedDict([('o0', Plain()), ('o1', 'text'), ('o2', b'bytes')]), 'text',)), 'd2': True}), y=RR({0, 1}, key=AT(x=[AT(x=[], y='日本'), {0, 1, 2, 3}, Plain()], y=Auto(Ang(1+2j, name=1+2j), b=(Plain(),))))), b=Auto(AT(x={'k0': deque([None, ['日本', 1, 1+2j]]), 'k1': Ang(set(), name=(b'bytes',)), 'k2': NT(Auto(True, b='日本'), {0, 1, 2}), 'k3': {}}, y=set()), b=deque([NT(Auto(AT(x=(), y=range(5)), b='text'), Auto({0, 1, 2, 3}, b={0, 1, 2})), (defaultdict(list, {'d0': Counter({'c0': 1, 'c1': 2, 'c2': 3, 'c3': 4})}), Auto(True, b=[None, set()]), 2.5,), NT((['日本'], '日本',), (['日本'], '日本',))])), c=[2.5, deque([[{'k0': {0, 1, 2}, 'k1': [Auto(Plain(), b=Plain()), Counter({'c0': 1, 'c1': 2, 'c2': 3}), ('text', 1, True,), {'k0': None}], 'k2': [NT(range(5), []), 1, (True, None, 1+2j, 1+2j,)]}, 'text', OrderedDict([('o0', Ang(set(), name=Auto(b'bytes', b=True))), ('o1', DC(a={'k0': None, 'k1': (), 'k2': []}, b=Auto(1+2j, b=2.5), c=[True])), ('o2', (1, b'bytes',)), ('o3', {0})])]])])
def scn():
    pprint(obj, console=c, max_depth=0, max_string=3)
run('main', scn)
flush(c, 'main')
