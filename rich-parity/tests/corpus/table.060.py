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
c = mk(width=100, color='standard')
def scn():
    tb = Table(show_footer=True, show_header=False)
    tb.add_column('col0', vertical='bottom')
    tb.add_column('col1', vertical='middle')
    tb.add_row("x", "three\nlines\nhere")
    tb.add_row("long text that has to wrap inside a narrow column", "two\nlines")
    tb.add_row("two\nlines", "[b]markup[/b]\n[i]x[/i]")
    for col, f in zip(tb.columns, ['f\ng', 'f\ng\nh']):
        col.footer = f
    c.print(tb)
run('main', scn)
flush(c, 'main')
