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
c = mk(width=60, color='truecolor', record=True)
def scn():
    from rich.progress import Progress, BarColumn, TextColumn
    from rich.live import Live
    p = Progress(TextColumn('{task.description}'), BarColumn(bar_width=20), TextColumn('{task.percentage:>3.0f}%'), console=c, auto_refresh=False)
    t = p.add_task('job', total=10, completed=4)
    c.print(p.make_group() if hasattr(p, 'make_group') else p)
run('main', scn)
flush(c, 'main')
exported(c, 'rec')
