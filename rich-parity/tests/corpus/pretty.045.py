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
c = mk(width=40, color='256')
obj = AT(x=RR(Auto(NT('text', 'a longer string value that is not so short'), b=[defaultdict(list, {'d0': None, 'd1': None, 'd2': b'bytes', 'd3': set()}), ['text']]), key=NT(OrderedDict([('o0', deque([1+2j, True, set()])), ('o1', defaultdict(list, {'d0': Plain(), 'd1': set()})), ('o2', (Plain(), 'a longer string value that is not so short', None, 'text',))]), Counter({'c0': 1, 'c1': 2, 'c2': 3}))), y=True)
def scn():
    emit('pretty_repr', pretty_repr(obj, max_depth=None, max_width=40))
run('main', scn)
flush(c, 'main')
