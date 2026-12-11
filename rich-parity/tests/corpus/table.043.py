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
c = mk(width=80, color='truecolor')
def scn():
    tb = Table()
    tb.add_column('col0\nsecond\nthird', vertical='bottom', justify='right')
    tb.add_row("a\nb\nc\nd\ne", style='on red')
    tb.add_row("")
    tb.add_row(Panel("boxed", expand=False), style='underline')
    c.print(tb)
run('main', scn)
flush(c, 'main')
