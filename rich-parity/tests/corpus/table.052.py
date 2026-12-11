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
c = mk(width=40, color='truecolor')
def scn():
    tb = Table(box=box.DOUBLE, show_header=False, caption='caption text')
    tb.add_column('col0\nsecond\nthird', vertical='middle', justify='center', style='dim green')
    tb.add_column('col1', vertical='middle')
    tb.add_column('col2', vertical='top')
    tb.add_row("[b]markup[/b]\n[i]x[/i]", "three\nlines\nhere", "a\nb\nc\nd\ne")
    tb.add_row("", "three\nlines\nhere", "two\nlines")
    c.print(tb)
run('main', scn)
flush(c, 'main')
