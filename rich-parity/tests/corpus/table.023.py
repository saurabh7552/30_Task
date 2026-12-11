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
c = mk(width=100, color='256')
def scn():
    tb = Table()
    tb.add_column('col0\nsecond', vertical='middle')
    tb.add_column('col1\nsecond\nthird', vertical='middle')
    tb.add_row("日本語\nテスト", Panel("boxed", expand=False))
    tb.add_row("long text that has to wrap inside a narrow column", "[b]markup[/b]\n[i]x[/i]")
    tb.add_row(Pretty([1, 2, 3]), "[b]markup[/b]\n[i]x[/i]")
    c.print(tb)
run('main', scn)
flush(c, 'main')
