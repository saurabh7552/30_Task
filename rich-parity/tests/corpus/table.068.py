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
c = mk(width=80, color='truecolor', record=True)
def scn():
    tb = Table()
    tb.add_column('col0', vertical='bottom', header_style='on yellow')
    tb.add_column('col1\nsecond\nthird', vertical='middle', justify='center', header_style='italic')
    tb.add_row("x", "one")
    tb.add_row("one", "three\nlines\nhere")
    tb.add_row("日本語\nテスト", "one")
    c.print(tb)
run('main', scn)
flush(c, 'main')
exported(c, 'rec')
