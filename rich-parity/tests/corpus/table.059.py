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
c = mk(width=60, color='truecolor', record=True)
def scn():
    tb = Table(box=box.ASCII, show_header=False)
    tb.add_column('col0\nsecond\nthird', vertical='middle', no_wrap=True)
    tb.add_column('col1\nsecond\nthird', vertical='middle', justify='center', no_wrap=True, min_width=10)
    tb.add_column('col2', vertical='top')
    tb.add_column('col3\nsecond', vertical='top', min_width=6)
    tb.add_row("one", Text("styled\nmulti", style="bold green"), "three\nlines\nhere", "one")
    tb.add_row("two\nlines", "日本語\nテスト", Panel("boxed", expand=False), "two\nlines", style='underline')
    c.print(tb)
run('main', scn)
flush(c, 'main')
exported(c, 'rec')
