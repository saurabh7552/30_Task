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
c = mk(width=60, color='standard')
def scn():
    t = Tree(JSON('{"a": [1, 2]}', indent=4), hide_root=True)
    t.add(JSON.from_data({'b': {'c': None}, 'd': [True, 'x'*20]}, indent=4, sort_keys=True))
    t.add('plain').add(Pretty({'x': (1, 2)}))
    c.print(t)
run('main', scn)
flush(c, 'main')
