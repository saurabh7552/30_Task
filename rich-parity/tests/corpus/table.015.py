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
c = mk(width=60, color=None)
def scn():
    tb = Table(box=box.HEAVY_HEAD, show_footer=True)
    tb.add_column('col0\nsecond\nthird', vertical='middle')
    tb.add_column('col1', justify='center')
    tb.add_column('col2\nsecond\nthird', vertical='top')
    tb.add_row(Panel("boxed", expand=False), "", Text("styled\nmulti", style="bold green"))
    tb.add_row("a\nb\nc\nd\ne", "", "[b]markup[/b]\n[i]x[/i]", style='on red')
    tb.add_row("long text that has to wrap inside a narrow column", Text("styled\nmulti", style="bold green"), "日本語\nテスト")
    for col, f in zip(tb.columns, ['f\ng\nh', 'f', 'f\ng\nh']):
        col.footer = f
    c.print(tb)
run('main', scn)
flush(c, 'main')
