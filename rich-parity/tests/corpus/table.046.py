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
c = mk(width=80, color='256')
def scn():
    tb = Table(box=box.SQUARE, show_lines=True, row_styles=['on grey11', 'on grey23'], leading=1, show_footer=True, title='Table title')
    tb.add_column('col0', vertical='top', style='on blue')
    tb.add_row("")
    for col, f in zip(tb.columns, ['f']):
        col.footer = f
    c.print(tb)
run('main', scn)
flush(c, 'main')
