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
c = mk(width=60, color='256', encoding='ascii')
def scn():
    t = Tree(Text.from_markup("[b]x[/b] y [green]z[/green]"))
    n1 = t.add("é́ combining", guide_style='underline')
    n2 = n1.add(Text("styled", style="magenta"), style='bold yellow on blue', guide_style='underline')
    c.print(t)
run('main', scn)
flush(c, 'main')
