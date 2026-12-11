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
c = mk(width=100, color='256', record=True)
def scn():
    tb = Table(box=box.DOUBLE, row_styles=['bold', 'none'], style='on #202020')
    tb.add_column('col0\nsecond\nthird', vertical='top', style='red')
    tb.add_column('col1', vertical='middle')
    tb.add_row(Pretty([1, 2, 3]), "日本語\nテスト")
    tb.add_row("long text that has to wrap inside a narrow column", "three\nlines\nhere")
    tb.add_row("three\nlines\nhere", "long text that has to wrap inside a narrow column")
    c.print(tb)
run('main', scn)
flush(c, 'main')
exported(c, 'rec')
