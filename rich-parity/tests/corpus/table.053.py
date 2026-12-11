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
c = mk(width=24, color=None)
def scn():
    tb = Table(box=box.DOUBLE, show_footer=True, caption='caption text')
    tb.add_column('col0', vertical='top')
    tb.add_column('col1', vertical='middle', justify='left', no_wrap=True)
    tb.add_column('col2\nsecond')
    tb.add_column('col3', vertical='bottom', header_style='italic', min_width=10)
    tb.add_row("😀", Panel("boxed", expand=False), "a\nb\nc\nd\ne", "x")
    for col, f in zip(tb.columns, ['f\ng\nh', 'f\ng', 'f\ng', 'f\ng']):
        col.footer = f
    c.print(tb)
run('main', scn)
flush(c, 'main')
