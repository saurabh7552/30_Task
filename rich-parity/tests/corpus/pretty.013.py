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
c = mk(width=100, color='truecolor')
obj = DC(a=AT(x=[b'bytes', set()], y=deque(['text', b'bytes', range(5)])), b=1, c=[{'k0': {'k0': '日本'}, 'k1': NT(Plain(), '日本'), 'k2': deque([None, 'a longer string value that is not so short', None])}])
def scn():
    c.print(Panel(Pretty(obj, max_depth=2, expand_all=True), title='p'))
    tb = Table('a', 'b'); tb.add_row(Pretty(obj, max_depth=2, expand_all=True), 'x'); c.print(tb)
run('main', scn)
flush(c, 'main')
