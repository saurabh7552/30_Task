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
c = mk(width=30, color='256')
obj = DC(a=OrderedDict([('o0', [b'bytes', {}]), ('o1', 2.5), ('o2', {'k0': Plain(), 'k1': []}), ('o3', [2.5, 'a longer string value that is not so short', set()])]), b='text', c=[deque([deque(['日本', 1]), 2.5])])
def scn():
    emit('pretty_repr', pretty_repr(obj, expand_all=True, max_length=1, max_width=40))
run('main', scn)
flush(c, 'main')
