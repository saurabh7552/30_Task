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
    tb = Table(show_lines=True, leading=1, padding=(1, 2))
    tb.add_column('col0', vertical='middle', justify='right')
    tb.add_column('col1\nsecond', vertical='middle', justify='right')
    tb.add_column('col2\nsecond\nthird')
    tb.add_row("", Text("styled\nmulti", style="bold green"), "a\nb\nc\nd\ne", style='on red', end_section=True)
    tb.add_row(Pretty([1, 2, 3]), "one", "a\nb\nc\nd\ne", style='underline')
    tb.add_row(Pretty([1, 2, 3]), "long text that has to wrap inside a narrow column", Panel("boxed", expand=False))
    tb.add_row("😀", "two\nlines", "three\nlines\nhere")
    c.print(tb)
run('main', scn)
flush(c, 'main')
