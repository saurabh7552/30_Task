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
c = mk(width=24, color='256', record=True)
def scn():
    tb = Table(show_lines=True, row_styles=['on grey11', 'on grey23'], padding=(1, 2), show_header=False, title='Table title')
    tb.add_column('col0\nsecond\nthird', vertical='top')
    tb.add_row("a\nb\nc\nd\ne", style='bold')
    tb.add_row("[b]markup[/b]\n[i]x[/i]")
    tb.add_row(Panel("boxed", expand=False))
    c.print(tb)
run('main', scn)
flush(c, 'main')
exported(c, 'rec')
