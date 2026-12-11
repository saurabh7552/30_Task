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
c = mk(width=40, color='truecolor')
obj = defaultdict(list, {'d0': ([defaultdict(list, {'d0': 1, 'd1': {'k0': '日本', 'k1': 2.5}}), {'k0': (), 'k1': True, 'k2': {'k0': []}}, 1], [DC(a=[range(5), b'bytes'], b=[range(5), b'bytes'], c=[]), b'bytes', Plain()],), 'd1': {'k0': Counter({'c0': 1, 'c1': 2})}})
def scn():
    emit('pretty_repr', pretty_repr(obj, max_depth=4, expand_all=True, max_width=20))
run('main', scn)
flush(c, 'main')
