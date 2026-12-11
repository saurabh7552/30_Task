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
c = mk(width=80, color='truecolor', legacy_windows=True)
def scn():
    tb = Table(show_lines=True, leading=1, padding=(0, 3), caption='caption text')
    tb.add_column('col0', vertical='middle', justify='center', min_width=6)
    tb.add_row(Tree("t").add("leaf") and Tree("tree", hide_root=False))
    tb.add_row(Panel("boxed", expand=False))
    c.print(tb)
run('main', scn)
flush(c, 'main')
