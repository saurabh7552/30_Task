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
c = mk(width=40, color='256')
obj = {'k0': defaultdict(list, {'d0': ([], 1+2j, 1, {},), 'd1': set(), 'd2': Auto([], b=Plain())}), 'k1': {'k0': deque([1, True, 1]), 'k1': DC(a='日本', b=(), c=['日本']), 'k2': AT(x=True, y=None)}, 'k2': {'k0': [1, 'text', True], 'k1': AT(x=range(5), y=range(5))}}
def scn():
    emit('pretty_repr', pretty_repr(obj, max_depth=2, max_width=30))
run('main', scn)
flush(c, 'main')
