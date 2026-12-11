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
c = mk(width=40, color='256', legacy_windows=True, height=14)
def scn():
    c.print(Panel(Padding("a\nb\nc\nd\ne\nf\ng", 1), height=8))
    c.print(Padding("a\nb\nc\nd\ne\nf\ng", 1))
run('main', scn)
flush(c, 'main')
