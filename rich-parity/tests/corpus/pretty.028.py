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
c = mk(width=20, color='truecolor', legacy_windows=True)
obj = Auto(deque(['日本', [{'k0': {'k0': 1+2j, 'k1': '日本'}, 'k1': Auto(2.5, b=2.5)}, [{0, 1, 2}, '日本', ('日本', 'text', 1,)], {'k0': DC(a=1+2j, b=1+2j, c=[{}]), 'k1': (Plain(),), 'k2': [(), 1]}], (2.5,), {'k0': {'k0': NT(None, b'bytes'), 'k1': NT(Plain(), None), 'k2': ['a longer string value that is not so short'], 'k3': defaultdict(list, {'d0': 2.5, 'd1': {}, 'd2': 'a longer string value that is not so short', 'd3': '日本'})}}]), b=[(), [[{0}, (b'bytes', [], range(5), None,)]], Auto({0, 1, 2, 3}, b=AT(x=RR(1, key=set()), y=None)), True])
def scn():
    c.print(Panel(Pretty(obj, max_depth=1), title='p'))
    tb = Table('a', 'b'); tb.add_row(Pretty(obj, max_depth=1), 'x'); c.print(tb)
run('main', scn)
flush(c, 'main')
