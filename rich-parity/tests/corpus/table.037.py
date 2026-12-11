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
c = mk(width=24, color='standard', record=True)
def scn():
    tb = Table(show_lines=True, row_styles=['on grey11', 'on grey23'], caption='caption text')
    tb.add_column('col0\nsecond', vertical='top', justify='left')
    tb.add_column('col1\nsecond\nthird', vertical='top', justify='right')
    tb.add_column('col2\nsecond', vertical='middle', justify='center', header_style='bold magenta')
    tb.add_row("x", "x", Panel("boxed", expand=False))
    c.print(tb)
run('main', scn)
flush(c, 'main')
exported(c, 'rec')
