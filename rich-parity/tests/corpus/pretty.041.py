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
c = mk(width=20, color='standard')
obj = [RR(OrderedDict([('o0', {'k0': RR((), key=2.5)}), ('o1', Ang((), name=OrderedDict([('o0', {}), ('o1', range(5)), ('o2', 1)]))), ('o2', OrderedDict([('o0', ('日本',))]))]), key=OrderedDict([('o0', {'k0': RR((), key=2.5)}), ('o1', Ang((), name=OrderedDict([('o0', {}), ('o1', range(5)), ('o2', 1)]))), ('o2', OrderedDict([('o0', ('日本',))]))])), 1]
def scn():
    c.print(Panel(Pretty(obj, max_depth=0, expand_all=True), title='p'))
    tb = Table('a', 'b'); tb.add_row(Pretty(obj, max_depth=0, expand_all=True), 'x'); c.print(tb)
run('main', scn)
flush(c, 'main')
