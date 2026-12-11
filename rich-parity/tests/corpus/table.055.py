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
c = mk(width=40, color='truecolor')
def scn():
    tb = Table(leading=1, collapse_padding=True)
    tb.add_column('col0', vertical='bottom')
    tb.add_column('col1\nsecond', vertical='middle', style='dim green')
    tb.add_column('col2', vertical='middle')
    tb.add_row("😀", "a\nb\nc\nd\ne", Text("styled\nmulti", style="bold green"))
    tb.add_row("one", Text("styled\nmulti", style="bold green"), "long text that has to wrap inside a narrow column")
    tb.add_row(Tree("t").add("leaf") and Tree("tree", hide_root=False), "one", Tree("t").add("leaf") and Tree("tree", hide_root=False), style='underline')
    c.print(tb)
run('main', scn)
flush(c, 'main')
