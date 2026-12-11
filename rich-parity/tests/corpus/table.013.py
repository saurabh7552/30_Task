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
c = mk(width=40, color='standard')
def scn():
    tb = Table(box=box.MINIMAL, padding=(0, 0), show_footer=True)
    tb.add_column('col0', vertical='bottom', no_wrap=True, min_width=10)
    tb.add_column('col1', vertical='middle', justify='right')
    tb.add_row(Panel("boxed", expand=False), "")
    tb.add_row(Text("styled\nmulti", style="bold green"), "x")
    tb.add_row("two\nlines", "", style='underline')
    tb.add_row("", "long text that has to wrap inside a narrow column")
    for col, f in zip(tb.columns, ['f', 'f']):
        col.footer = f
    c.print(tb)
run('main', scn)
flush(c, 'main')
