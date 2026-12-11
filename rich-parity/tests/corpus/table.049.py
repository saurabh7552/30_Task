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
c = mk(width=40, color='standard', encoding='ascii')
def scn():
    tb = Table(show_header=False, caption='caption text')
    tb.add_column('col0\nsecond', vertical='top', min_width=6)
    tb.add_column('col1', vertical='middle', style='red', min_width=6)
    tb.add_row(Panel("boxed", expand=False), "😀")
    c.print(tb)
run('main', scn)
flush(c, 'main')
