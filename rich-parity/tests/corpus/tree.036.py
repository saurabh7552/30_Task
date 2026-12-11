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
c = mk(width=30, color='truecolor', record=True)
def scn():
    t = Tree("a long label that is meant to wrap when the available width gets small enough", expanded=False, highlight=True)
    c.print(Panel(t, title='tree'))
run('main', scn)
flush(c, 'main')
exported(c, 'rec')
