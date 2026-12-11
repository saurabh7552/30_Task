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
c = mk(width=24, color=None)
def scn():
    tb = Table(box=box.SQUARE, row_styles=['bold', 'none'], padding=(0, 0), pad_edge=False, collapse_padding=True)
    tb.add_column('col0', justify='left')
    tb.add_column('col1', vertical='bottom')
    tb.add_column('col2', vertical='bottom')
    tb.add_row(Panel("boxed", expand=False), Text("styled\nmulti", style="bold green"), "long text that has to wrap inside a narrow column")
    tb.add_row("three\nlines\nhere", "日本語\nテスト", Pretty([1, 2, 3]))
    tb.add_row(Text("styled\nmulti", style="bold green"), "two\nlines", "one")
    tb.add_row("three\nlines\nhere", Text("styled\nmulti", style="bold green"), "one")
    c.print(tb)
run('main', scn)
flush(c, 'main')
