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
c = mk(width=60, color='256')
def scn():
    tb = Table(show_lines=True, style='on #202020')
    tb.add_column('col0', vertical='top', justify='right', style='bold', no_wrap=True)
    tb.add_column('col1', vertical='top', style='on blue')
    tb.add_row("long text that has to wrap inside a narrow column", "one")
    tb.add_row("x", "three\nlines\nhere", end_section=True)
    tb.add_row(Pretty([1, 2, 3]), Text("styled\nmulti", style="bold green"), style='on red')
    tb.add_row("", Pretty([1, 2, 3]), end_section=True)
    c.print(tb)
run('main', scn)
flush(c, 'main')
