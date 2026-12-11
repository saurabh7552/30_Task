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
obj = deque([AT(x=DC(a=[DC(a=set(), b='日本', c=[range(5)]), {0, 1, 2}, {'k0': 2.5, 'k1': 'text', 'k2': b'bytes', 'k3': range(5)}], b=OrderedDict([('o0', Counter({'c0': 1, 'c1': 2})), ('o1', deque([None, Plain(), None, 'text'])), ('o2', DC(a=b'bytes', b=Plain(), c=[None, 'text']))]), c=[]), y=OrderedDict([('o0', (OrderedDict([('o0', 2.5), ('o1', set()), ('o2', 'text')]), NT(1+2j, set()), [None],)), ('o1', deque([[set(), 'text', range(5)], DC(a='a longer string value that is not so short', b=(), c=[True]), AT(x='日本', y=range(5)), ('日本', (), 'text',)])), ('o2', RR(DC(a=[], b=Plain(), c=['日本', 2.5]), key=DC(a=[], b=Plain(), c=['日本', 2.5])))]))])
def scn():
    c.print(Pretty(obj, max_depth=0, max_length=2, indent_guides=True))
run('main', scn)
flush(c, 'main')
