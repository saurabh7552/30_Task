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
c = mk(width=40, color=None)
obj = ({'k0': defaultdict(list, {'d0': 'a longer string value that is not so short', 'd1': 'a longer string value that is not so short', 'd2': 'text'}), 'k1': 'text', 'k2': RR('text', key=1+2j)}, (range(5),), (AT(x=1+2j, y=1+2j), ('a longer string value that is not so short', [], 1,), Ang(1+2j, name=b'bytes'), {0, 1, 2},), deque([['日本', (), [], []], NT('a longer string value that is not so short', 'a longer string value that is not so short'), OrderedDict([('o0', 'text')])]),)
def scn():
    c.print(Panel(Pretty(obj, max_depth=1), title='p'))
    tb = Table('a', 'b'); tb.add_row(Pretty(obj, max_depth=1), 'x'); c.print(tb)
run('main', scn)
flush(c, 'main')
