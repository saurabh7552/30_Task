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
c = mk(width=80, color='truecolor', encoding='ascii')
def scn():
    tb = Table(box=box.DOUBLE, leading=1, style='on #202020', collapse_padding=True)
    tb.add_column('col0', vertical='bottom', min_width=6)
    tb.add_column('col1\nsecond\nthird', vertical='top', justify='left', no_wrap=True)
    tb.add_row(Pretty([1, 2, 3]), "three\nlines\nhere")
    tb.add_row("日本語\nテスト", "x")
    tb.add_row(Text("styled\nmulti", style="bold green"), "three\nlines\nhere")
    tb.add_row("long text that has to wrap inside a narrow column", "日本語\nテスト", style='on red')
    c.print(tb)
run('main', scn)
flush(c, 'main')
