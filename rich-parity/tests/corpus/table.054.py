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
c = mk(width=40, color='truecolor', encoding='ascii')
def scn():
    tb = Table(leading=1, show_footer=True, show_header=False, caption='caption text')
    tb.add_column('col0\nsecond\nthird', vertical='bottom', justify='left', style='on blue', no_wrap=True, header_style='bold magenta')
    tb.add_column('col1\nsecond', vertical='bottom')
    tb.add_row("日本語\nテスト", "日本語\nテスト")
    for col, f in zip(tb.columns, ['f\ng', 'f\ng']):
        col.footer = f
    c.print(tb)
run('main', scn)
flush(c, 'main')
