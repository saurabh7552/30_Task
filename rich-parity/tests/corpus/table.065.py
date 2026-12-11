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
c = mk(width=24, color='truecolor', record=True)
def scn():
    tb = Table(box=box.DOUBLE, leading=1, style='on #202020')
    tb.add_column('col0', vertical='middle')
    tb.add_column('col1\nsecond\nthird', vertical='middle')
    tb.add_row("x", "")
    c.print(tb)
run('main', scn)
flush(c, 'main')
exported(c, 'rec')
