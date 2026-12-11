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
obj = {'k0': {'k0': OrderedDict([('o0', {'k0': 1+2j, 'k1': Plain(), 'k2': 1}), ('o1', {'k0': range(5), 'k1': b'bytes'})])}, 'k1': Ang({'k0': defaultdict(list, {'d0': 1+2j, 'd1': b'bytes'}), 'k1': AT(x=1+2j, y=2.5), 'k2': Ang(True, name=None)}, name=(NT(b'bytes', Plain()), Ang(1, name=range(5)), [{}, True, 'text'], Plain(),))}
def scn():
    c.print(Panel(Pretty(obj, max_depth=2, max_string=3), title='p'))
    tb = Table('a', 'b'); tb.add_row(Pretty(obj, max_depth=2, max_string=3), 'x'); c.print(tb)
run('main', scn)
flush(c, 'main')
