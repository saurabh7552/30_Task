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
c = mk(width=60, color='standard', encoding='ascii')
def scn():
    tb = Table(row_styles=['on grey11', 'on grey23'], caption='caption text', collapse_padding=True)
    tb.add_column('col0')
    tb.add_column('col1', vertical='top', style='dim green', no_wrap=True, header_style='on yellow')
    tb.add_column('col2', justify='center', no_wrap=True)
    tb.add_row("日本語\nテスト", Tree("t").add("leaf") and Tree("tree", hide_root=False), "x")
    c.print(tb)
run('main', scn)
flush(c, 'main')
