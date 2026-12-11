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
c = mk(width=24, color='truecolor')
def scn():
    tb = Table(box=box.SIMPLE, leading=1, expand=True, pad_edge=False)
    tb.add_column('col0', vertical='bottom', justify='left', style='on blue', header_style='bold magenta')
    tb.add_column('col1', vertical='bottom')
    tb.add_column('col2\nsecond', vertical='middle', no_wrap=True)
    tb.add_column('col3', justify='left', header_style='bold magenta')
    tb.add_row("日本語\nテスト", "😀", "😀", Pretty([1, 2, 3]))
    c.print(tb)
run('main', scn)
flush(c, 'main')
