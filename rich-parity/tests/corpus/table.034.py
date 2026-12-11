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
c = mk(width=24, color='truecolor', encoding='ascii', legacy_windows=True)
def scn():
    tb = Table(box=box.HEAVY_HEAD, row_styles=['dim', ''])
    tb.add_column('col0\nsecond\nthird', vertical='middle', justify='left', style='dim green', no_wrap=True, min_width=10)
    tb.add_row("")
    tb.add_row("x")
    tb.add_row("long text that has to wrap inside a narrow column")
    tb.add_row(Panel("boxed", expand=False))
    c.print(tb)
run('main', scn)
flush(c, 'main')
