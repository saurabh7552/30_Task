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
c = mk(width=30, color='standard')
def scn():
    tb = Table(box=box.HEAVY_HEAD, show_lines=True, row_styles=['on grey11', 'on grey23'], show_footer=True, style='on #202020')
    tb.add_column('col0', vertical='bottom', justify='left')
    tb.add_row("日本語\nテスト")
    tb.add_row("😀", style='underline')
    tb.add_row("x")
    tb.add_row("a\nb\nc\nd\ne")
    for col, f in zip(tb.columns, ['f\ng\nh']):
        col.footer = f
    c.print(tb)
run('main', scn)
flush(c, 'main')
