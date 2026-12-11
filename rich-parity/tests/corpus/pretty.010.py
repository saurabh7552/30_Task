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
c = mk(width=60, color='truecolor', encoding='ascii', record=True)
obj = Counter({'c0': 1, 'c1': 2, 'c2': 3, 'c3': 4})
def scn():
    c.print(Panel(Pretty(obj, max_length=1), title='p'))
    tb = Table('a', 'b'); tb.add_row(Pretty(obj, max_length=1), 'x'); c.print(tb)
run('main', scn)
flush(c, 'main')
exported(c, 'rec')
