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
c = mk(width=80, color=None)
def scn():
    tb = Table(box=box.ROUNDED, show_lines=True, leading=1)
    tb.add_column('col0\nsecond\nthird', vertical='bottom', justify='right')
    tb.add_column('col1', vertical='top', min_width=6)
    tb.add_column('col2\nsecond\nthird', vertical='top', header_style='italic', min_width=10)
    tb.add_row("three\nlines\nhere", "", Panel("boxed", expand=False))
    tb.add_row("a\nb\nc\nd\ne", Panel("boxed", expand=False), "one")
    c.print(tb)
run('main', scn)
flush(c, 'main')
