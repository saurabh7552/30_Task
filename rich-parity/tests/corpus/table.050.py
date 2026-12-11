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
c = mk(width=24, color='truecolor')
def scn():
    tb = Table(show_lines=True, row_styles=['on grey11', 'on grey23'], style='on #202020')
    tb.add_column('col0', no_wrap=True)
    tb.add_column('col1', justify='left')
    tb.add_column('col2', vertical='top', style='dim green')
    tb.add_column('col3\nsecond\nthird', vertical='middle', header_style='on yellow')
    tb.add_row(Panel("boxed", expand=False), "", "[b]markup[/b]\n[i]x[/i]", "two\nlines")
    tb.add_row("[b]markup[/b]\n[i]x[/i]", "three\nlines\nhere", "a\nb\nc\nd\ne", "")
    tb.add_row("😀", "", "long text that has to wrap inside a narrow column", "日本語\nテスト")
    tb.add_row(Panel("boxed", expand=False), Tree("t").add("leaf") and Tree("tree", hide_root=False), Text("styled\nmulti", style="bold green"), "long text that has to wrap inside a narrow column", end_section=True)
    c.print(tb)
run('main', scn)
flush(c, 'main')
