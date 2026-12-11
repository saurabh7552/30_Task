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
c = mk(width=40, color='truecolor')
def scn():
    tb = Table(box=box.ASCII, leading=1, padding=(0, 0), title='Table title')
    tb.add_column('col0\nsecond', vertical='bottom', justify='right', style='dim green', min_width=10)
    tb.add_column('col1\nsecond', vertical='top', style='bold')
    tb.add_column('col2\nsecond\nthird', vertical='bottom', style='dim green', header_style='on yellow')
    tb.add_row("one", "", "one")
    c.print(tb)
run('main', scn)
flush(c, 'main')
