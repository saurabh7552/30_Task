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
    tb = Table(box=box.MINIMAL, show_lines=True, row_styles=['bold', 'none'])
    tb.add_column('col0\nsecond')
    tb.add_column('col1\nsecond', vertical='middle')
    tb.add_row("[b]markup[/b]\n[i]x[/i]", "日本語\nテスト", style='bold')
    tb.add_row("[b]markup[/b]\n[i]x[/i]", "x")
    tb.add_row("[b]markup[/b]\n[i]x[/i]", "one")
    tb.add_row(Tree("t").add("leaf") and Tree("tree", hide_root=False), "two\nlines")
    c.print(tb)
run('main', scn)
flush(c, 'main')
