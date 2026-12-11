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
c = mk(width=30, color='256', encoding='ascii')
obj = {'k0': range(5), 'k1': RR({0}, key={0}), 'k2': Auto({'k0': defaultdict(list, {'d0': {'k0': 1+2j, 'k1': []}, 'd1': (), 'd2': [b'bytes', 'a longer string value that is not so short', None]}), 'k1': [range(5)], 'k2': {'k0': Auto(None, b=()), 'k1': 'a longer string value that is not so short', 'k2': NT(None, 2.5)}, 'k3': Counter({'c0': 1, 'c1': 2, 'c2': 3, 'c3': 4})}, b=()), 'k3': {'k0': NT({'k0': range(5), 'k1': Auto(2.5, b=1+2j), 'k2': [], 'k3': 2.5}, NT({0}, {0})), 'k1': {'k0': b'bytes', 'k1': AT(x=1+2j, y={'k0': Plain(), 'k1': range(5), 'k2': []})}}}
def scn():
    emit('pretty_repr', pretty_repr(obj, expand_all=True, max_length=2, max_width=80))
run('main', scn)
flush(c, 'main')
