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
c = mk(width=100, color='256', legacy_windows=True)
def scn():
    tb = Table(box=box.ASCII)
    tb.add_column('col0\nsecond\nthird', vertical='middle', justify='right', style='bold', no_wrap=True, header_style='italic')
    tb.add_column('col1\nsecond\nthird', style='on blue')
    tb.add_column('col2\nsecond\nthird', vertical='middle')
    tb.add_row("", "three\nlines\nhere", "😀", style='on red', end_section=True)
    c.print(tb)
run('main', scn)
flush(c, 'main')
