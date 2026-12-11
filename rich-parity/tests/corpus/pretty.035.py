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
c = mk(width=30, color='truecolor')
obj = Auto(Auto(defaultdict(list, {'d0': range(5), 'd1': b'bytes', 'd2': ({0, 1, 2},)}), b=defaultdict(list, {'d0': range(5), 'd1': b'bytes', 'd2': ({0, 1, 2},)})), b={'k0': {'k0': AT(x=[b'bytes', range(5), '日本'], y=2.5)}})
def scn():
    c.print(Panel(Pretty(obj, max_depth=0), title='p'))
    tb = Table('a', 'b'); tb.add_row(Pretty(obj, max_depth=0), 'x'); c.print(tb)
run('main', scn)
flush(c, 'main')
