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
c = mk(width=40, color=None)
def scn():
    tb = Table(row_styles=['dim', ''], leading=1, title='Table title', pad_edge=False)
    tb.add_column('col0\nsecond', vertical='bottom')
    tb.add_column('col1\nsecond', vertical='top', style='red', no_wrap=True, header_style='italic')
    tb.add_row("three\nlines\nhere", "two\nlines", end_section=True)
    c.print(tb)
run('main', scn)
flush(c, 'main')
