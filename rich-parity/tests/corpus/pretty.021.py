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
c = mk(width=100, color='256', encoding='ascii')
obj = defaultdict(list, {'d0': Auto(OrderedDict([('o0', {'k0': 'a longer string value that is not so short'}), ('o1', {0}), ('o2', RR(b'bytes', key={})), ('o3', True)]), b={'k0': RR('a longer string value that is not so short', key='a longer string value that is not so short'), 'k1': AT(x={}, y=()), 'k2': Auto(1+2j, b=True)}), 'd1': {'k0': [[1+2j, 1+2j, Plain(), '日本'], Counter({'c0': 1, 'c1': 2, 'c2': 3, 'c3': 4}), Ang(1+2j, name=range(5))]}, 'd2': (DC(a={0}, b=AT(x='日本', y='日本'), c=[]), 1, {'k0': range(5), 'k1': Plain(), 'k2': RR(1+2j, key=())},)})
def scn():
    emit('pretty_repr', pretty_repr(obj, max_depth=0, max_width=80))
run('main', scn)
flush(c, 'main')
