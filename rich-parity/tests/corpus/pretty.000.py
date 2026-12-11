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
c = mk(width=30, color=None, legacy_windows=True)
obj = defaultdict(list, {'d0': [['text', Plain(), None], 'text', [None, (), 1, set()]], 'd1': {'k0': {'k0': 1+2j, 'k1': 'text', 'k2': 1}, 'k1': {'k0': None, 'k1': '日本', 'k2': {}, 'k3': 1+2j}, 'k2': {'k0': 'a longer string value that is not so short'}}, 'd2': ((1,), {'k0': 'a longer string value that is not so short', 'k1': b'bytes', 'k2': 2.5}, [None],), 'd3': RR([Plain()], key={'k0': []})})
def scn():
    c.print(Pretty(obj, max_depth=2, max_length=3))
run('main', scn)
flush(c, 'main')
