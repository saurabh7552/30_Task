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
c = mk(width=100, color='standard')
def scn():
    tb = Table(box=box.MINIMAL, row_styles=['bold', 'none'], expand=True)
    tb.add_column('col0', justify='left')
    tb.add_column('col1\nsecond', vertical='middle', no_wrap=True)
    tb.add_column('col2\nsecond')
    tb.add_column('col3', vertical='top', style='red', header_style='bold magenta', min_width=6)
    tb.add_row("three\nlines\nhere", "long text that has to wrap inside a narrow column", "", "[b]markup[/b]\n[i]x[/i]")
    tb.add_row(Pretty([1, 2, 3]), "😀", Pretty([1, 2, 3]), Pretty([1, 2, 3]))
    c.print(tb)
run('main', scn)
flush(c, 'main')
