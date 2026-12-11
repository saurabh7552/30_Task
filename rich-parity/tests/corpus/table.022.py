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
    tb = Table(box=box.DOUBLE, expand=True, title='Table title')
    tb.add_column('col0\nsecond\nthird', vertical='middle', justify='left')
    tb.add_column('col1')
    tb.add_row("😀", "日本語\nテスト")
    tb.add_row("long text that has to wrap inside a narrow column", "one", style='underline')
    tb.add_row("two\nlines", "long text that has to wrap inside a narrow column")
    c.print(tb)
run('main', scn)
flush(c, 'main')
