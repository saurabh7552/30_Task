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
c = mk(width=80, color='standard')
def scn():
    tb = Table(row_styles=['bold', 'none'], caption='caption text')
    tb.add_column('col0', vertical='top', style='red', header_style='bold magenta')
    tb.add_column('col1\nsecond', vertical='top', header_style='italic')
    tb.add_column('col2\nsecond', vertical='top')
    tb.add_row("one", "three\nlines\nhere", Pretty([1, 2, 3]))
    tb.add_row("long text that has to wrap inside a narrow column", Panel("boxed", expand=False), "日本語\nテスト")
    tb.add_row(Panel("boxed", expand=False), "one", "😀")
    tb.add_row(Tree("t").add("leaf") and Tree("tree", hide_root=False), "two\nlines", Panel("boxed", expand=False))
    c.print(tb)
run('main', scn)
flush(c, 'main')
