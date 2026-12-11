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
c = mk(width=80, color=None, encoding='ascii')
def scn():
    tb = Table(show_lines=True, leading=1)
    tb.add_column('col0', vertical='middle')
    tb.add_column('col1', style='dim green')
    tb.add_column('col2\nsecond\nthird', vertical='middle')
    tb.add_row("[b]markup[/b]\n[i]x[/i]", "[b]markup[/b]\n[i]x[/i]", "two\nlines")
    tb.add_row("one", "[b]markup[/b]\n[i]x[/i]", "[b]markup[/b]\n[i]x[/i]")
    tb.add_row("😀", "", "😀")
    tb.add_row(Text("styled\nmulti", style="bold green"), "one", "one")
    c.print(tb)
run('main', scn)
flush(c, 'main')
