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
    t = Tree("tab\tchar", style='bold yellow on blue', hide_root=False)
    t.add("tab\tchar")
    t.add(Text.from_markup("[b]x[/b] y [green]z[/green]"), guide_style='blue', expanded=False)
    c.print(t)
run('main', scn)
flush(c, 'main')
exported(c, 'rec')
