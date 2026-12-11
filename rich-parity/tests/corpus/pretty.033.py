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
c = mk(width=100, color='standard')
obj = NT(AT(x=RR(Plain(), key=1+2j), y=AT(x=2.5, y=1)), RR(RR(b'bytes', key=1+2j), key=RR(b'bytes', key=1+2j)))
def scn():
    emit('pretty_repr', pretty_repr(obj, max_depth=2, max_width=80))
run('main', scn)
flush(c, 'main')
