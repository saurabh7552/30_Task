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
c = mk(width=100, color='truecolor')
def scn():
    tb = Table(show_footer=True, show_header=False)
    tb.add_column('col0', justify='center', no_wrap=True)
    tb.add_column('col1', vertical='bottom')
    tb.add_row(Pretty([1, 2, 3]), "😀", style='bold')
    for col, f in zip(tb.columns, ['f\ng\nh', 'f\ng']):
        col.footer = f
    c.print(tb)
run('main', scn)
flush(c, 'main')
