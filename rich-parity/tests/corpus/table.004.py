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
c = mk(width=100, color=None)
def scn():
    tb = Table(show_lines=True, padding=(0, 3), style='on #202020')
    tb.add_column('col0\nsecond', justify='left')
    tb.add_column('col1\nsecond', vertical='middle')
    tb.add_column('col2\nsecond', vertical='bottom', style='on blue')
    tb.add_column('col3')
    tb.add_row("three\nlines\nhere", "x", "three\nlines\nhere", "one")
    c.print(tb)
run('main', scn)
flush(c, 'main')
