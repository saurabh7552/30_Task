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
c = mk(width=20, color='256')
obj = [deque([DC(a=b'bytes', b=set(), c=[None, 'text']), defaultdict(list, {'d0': True}), Auto((), b=set()), RR(set(), key=1+2j)])]
def scn():
    c.print(Pretty(obj, max_depth=2, expand_all=True))
run('main', scn)
flush(c, 'main')
