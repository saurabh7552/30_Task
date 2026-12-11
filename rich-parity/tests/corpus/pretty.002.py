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
c = mk(width=20, color='standard')
obj = {'k0': NT(deque([{'k0': deque([True, 1+2j, 'text'])}]), OrderedDict([('o0', OrderedDict([('o0', {'k0': None, 'k1': (), 'k2': []}), ('o1', '日本'), ('o2', {'k0': {}, 'k1': True, 'k2': range(5)})])), ('o1', {'k0': DC(a=set(), b=b'bytes', c=[True]), 'k1': NT('text', 'text'), 'k2': Auto(Plain(), b=Plain())}), ('o2', Auto(Auto(b'bytes', b=True), b=AT(x=b'bytes', y=b'bytes')))])), 'k1': Counter({'c0': 1, 'c1': 2, 'c2': 3, 'c3': 4})}
def scn():
    emit('pretty_repr', pretty_repr(obj, max_depth=3, max_width=20))
run('main', scn)
flush(c, 'main')
