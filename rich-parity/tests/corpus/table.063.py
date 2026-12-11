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
c = mk(width=60, color='standard', record=True)
def scn():
    tb = Table(box=box.SQUARE, show_footer=True, show_header=False, expand=True, caption='caption text')
    tb.add_column('col0\nsecond\nthird', vertical='middle', justify='left')
    tb.add_row("", end_section=True)
    tb.add_row("one")
    for col, f in zip(tb.columns, ['f\ng\nh']):
        col.footer = f
    c.print(tb)
run('main', scn)
flush(c, 'main')
exported(c, 'rec')
