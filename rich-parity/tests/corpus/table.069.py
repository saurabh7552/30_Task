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
c = mk(width=40, color='standard', legacy_windows=True)
def scn():
    tb = Table(row_styles=['dim', ''], title='Table title', caption='caption text')
    tb.add_column('col0', vertical='middle', min_width=10)
    tb.add_column('col1', vertical='middle', header_style='italic', min_width=10)
    tb.add_row(Tree("t").add("leaf") and Tree("tree", hide_root=False), "😀")
    tb.add_row("", "x", end_section=True)
    c.print(tb)
run('main', scn)
flush(c, 'main')
