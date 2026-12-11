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
c = mk(width=30, color='truecolor')
def scn():
    tb = Table(padding=(0, 3), show_footer=True, caption='caption text', pad_edge=False)
    tb.add_column('col0', vertical='top', style='dim green', min_width=6)
    tb.add_column('col1\nsecond\nthird')
    tb.add_column('col2\nsecond\nthird', no_wrap=True)
    tb.add_row(Text("styled\nmulti", style="bold green"), "", "😀", style='underline')
    for col, f in zip(tb.columns, ['f', 'f\ng', 'f\ng']):
        col.footer = f
    c.print(tb)
run('main', scn)
flush(c, 'main')
