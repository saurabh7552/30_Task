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
c = mk(width=100, color='256', encoding='ascii')
def scn():
    tb = Table(box=box.HEAVY_HEAD, row_styles=['bold', 'none'], expand=True, title='Table title')
    tb.add_column('col0\nsecond\nthird', vertical='top', header_style='bold magenta')
    tb.add_column('col1', vertical='bottom', min_width=10)
    tb.add_row(Pretty([1, 2, 3]), Panel("boxed", expand=False), style='underline')
    tb.add_row("", "x")
    tb.add_row("long text that has to wrap inside a narrow column", "a\nb\nc\nd\ne")
    tb.add_row("", Tree("t").add("leaf") and Tree("tree", hide_root=False))
    c.print(tb)
run('main', scn)
flush(c, 'main')
