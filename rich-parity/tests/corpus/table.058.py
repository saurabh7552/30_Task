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
c = mk(width=40, color=None, encoding='ascii', record=True)
def scn():
    tb = Table(padding=(1, 2), show_footer=True)
    tb.add_column('col0\nsecond', min_width=10)
    tb.add_column('col1\nsecond\nthird', vertical='top', justify='right')
    tb.add_column('col2\nsecond\nthird', justify='right')
    tb.add_row("[b]markup[/b]\n[i]x[/i]", Pretty([1, 2, 3]), Panel("boxed", expand=False))
    tb.add_row(Pretty([1, 2, 3]), "[b]markup[/b]\n[i]x[/i]", "one")
    for col, f in zip(tb.columns, ['f\ng\nh', 'f\ng\nh', 'f\ng']):
        col.footer = f
    c.print(tb)
run('main', scn)
flush(c, 'main')
exported(c, 'rec')
