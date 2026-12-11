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
    tb = Table(row_styles=['on grey11', 'on grey23'], caption='caption text', style='on #202020')
    tb.add_column('col0\nsecond\nthird')
    tb.add_column('col1\nsecond', vertical='top', header_style='on yellow')
    tb.add_column('col2\nsecond', vertical='top')
    tb.add_row("long text that has to wrap inside a narrow column", "[b]markup[/b]\n[i]x[/i]", "two\nlines")
    tb.add_row("long text that has to wrap inside a narrow column", "日本語\nテスト", Tree("t").add("leaf") and Tree("tree", hide_root=False))
    tb.add_row("long text that has to wrap inside a narrow column", "two\nlines", "one")
    c.print(tb)
run('main', scn)
flush(c, 'main')
