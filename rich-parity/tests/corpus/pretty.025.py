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
c = mk(width=60, color='truecolor', encoding='ascii')
obj = [2.5, {'k0': NT({'k0': 'text', 'k1': 1}, defaultdict(list, {'d0': range(5), 'd1': 'a longer string value that is not so short'})), 'k1': [[1+2j], 1+2j], 'k2': {0, 1, 2}}, deque([AT(x=DC(a=None, b=None, c=[]), y=set()), Ang(AT(x=None, y=()), name=AT(x=None, y=()))])]
def scn():
    c.print(Pretty(obj, max_depth=3, indent_guides=True))
run('main', scn)
flush(c, 'main')
