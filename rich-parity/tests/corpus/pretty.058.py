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
obj = AT(x=NT('a longer string value that is not so short', {'k0': defaultdict(list, {'d0': {0, 1}, 'd1': {0, 1}, 'd2': DC(a=NT([], []), b=NT([], []), c=[]), 'd3': OrderedDict([('o0', 1+2j), ('o1', b'bytes')])})}), y=NT((), [NT((AT(x={}, y=1),), Ang(1+2j, name=AT(x='日本', y=b'bytes')))]))
def scn():
    emit('pretty_repr', pretty_repr(obj, max_depth=0, max_width=60))
run('main', scn)
flush(c, 'main')
