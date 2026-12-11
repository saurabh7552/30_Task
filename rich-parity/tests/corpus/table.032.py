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
    tb = Table(row_styles=['bold', 'none'])
    tb.add_column('col0\nsecond\nthird', vertical='bottom')
    tb.add_column('col1\nsecond', vertical='bottom', justify='right', no_wrap=True)
    tb.add_column('col2\nsecond\nthird', vertical='middle')
    tb.add_row("x", "日本語\nテスト", "two\nlines", end_section=True)
    tb.add_row("long text that has to wrap inside a narrow column", Panel("boxed", expand=False), Pretty([1, 2, 3]))
    tb.add_row("one", "", "two\nlines")
    tb.add_row("one", "one", "")
    c.print(tb)
run('main', scn)
flush(c, 'main')
