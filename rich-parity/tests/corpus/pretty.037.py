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
c = mk(width=40, color='standard')
obj = DC(a=[DC(a=Counter({'c0': 1, 'c1': 2, 'c2': 3}), b=DC(a='a longer string value that is not so short', b='a longer string value that is not so short', c=[]), c=[]), deque([{'k0': Plain()}]), {'k0': defaultdict(list, {'d0': 2.5, 'd1': range(5), 'd2': 'a longer string value that is not so short', 'd3': 'a longer string value that is not so short'}), 'k1': (1, Plain(),), 'k2': RR([], key=[])}], b='text', c=[{'k0': Auto(AT(x=(), y=()), b=deque([[]])), 'k1': NT(OrderedDict([('o0', range(5)), ('o1', None)]), DC(a=range(5), b=range(5), c=[])), 'k2': Ang(RR(1+2j, key=2.5), name={'k0': None, 'k1': 'a longer string value that is not so short', 'k2': {}, 'k3': 'text'})}])
def scn():
    pprint(obj, console=c, max_depth=3, expand_all=True)
run('main', scn)
flush(c, 'main')
