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
c = mk(width=100, color='standard', encoding='ascii', record=True)
def scn():
    tb = Table(box=box.ROUNDED, leading=1, padding=(1, 2))
    tb.add_column('col0\nsecond\nthird', justify='left')
    tb.add_column('col1\nsecond\nthird', vertical='middle', justify='center')
    tb.add_column('col2\nsecond\nthird', vertical='middle')
    tb.add_row("[b]markup[/b]\n[i]x[/i]", "a\nb\nc\nd\ne", "x")
    tb.add_row("😀", Panel("boxed", expand=False), "two\nlines")
    tb.add_row("long text that has to wrap inside a narrow column", "two\nlines", Panel("boxed", expand=False))
    tb.add_row("😀", Pretty([1, 2, 3]), Tree("t").add("leaf") and Tree("tree", hide_root=False), end_section=True)
    c.print(tb)
run('main', scn)
flush(c, 'main')
exported(c, 'rec')
