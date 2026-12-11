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
    tb = Table(box=box.ROUNDED, show_header=False, caption='caption text')
    tb.add_column('col0', vertical='middle', justify='left', header_style='on yellow')
    tb.add_column('col1', vertical='bottom')
    tb.add_column('col2', vertical='top')
    tb.add_row("😀", Panel("boxed", expand=False), "long text that has to wrap inside a narrow column")
    tb.add_row("[b]markup[/b]\n[i]x[/i]", "one", "")
    tb.add_row("long text that has to wrap inside a narrow column", Pretty([1, 2, 3]), "three\nlines\nhere")
    tb.add_row("one", Pretty([1, 2, 3]), "three\nlines\nhere", end_section=True)
    c.print(tb)
run('main', scn)
flush(c, 'main')
