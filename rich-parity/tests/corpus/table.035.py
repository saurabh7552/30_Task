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
c = mk(width=40, color=None)
def scn():
    tb = Table(box=box.MINIMAL, show_lines=True, row_styles=['on grey11', 'on grey23'], padding=(1, 2), caption='caption text')
    tb.add_column('col0', vertical='middle', no_wrap=True)
    tb.add_row(Panel("boxed", expand=False))
    tb.add_row("long text that has to wrap inside a narrow column")
    tb.add_row("[b]markup[/b]\n[i]x[/i]", style='underline')
    tb.add_row(Text("styled\nmulti", style="bold green"))
    c.print(tb)
run('main', scn)
flush(c, 'main')
