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
c = mk(width=24, color='256', encoding='ascii')
def scn():
    tb = Table(expand=True)
    tb.add_column('col0', vertical='top', justify='right')
    tb.add_column('col1\nsecond', vertical='top')
    tb.add_row("three\nlines\nhere", "long text that has to wrap inside a narrow column")
    tb.add_row("long text that has to wrap inside a narrow column", Panel("boxed", expand=False))
    tb.add_row("", "a\nb\nc\nd\ne")
    c.print(tb)
run('main', scn)
flush(c, 'main')
