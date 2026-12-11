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
obj = {'k0': NT(Counter({'c0': 1, 'c1': 2}), Counter({'c0': 1, 'c1': 2})), 'k1': Auto([], b=Counter({'c0': 1, 'c1': 2})), 'k2': Ang(Counter({'c0': 1, 'c1': 2}), name=range(5))}
def scn():
    c.print(Panel(Pretty(obj), title='p'))
    tb = Table('a', 'b'); tb.add_row(Pretty(obj), 'x'); c.print(tb)
run('main', scn)
flush(c, 'main')
