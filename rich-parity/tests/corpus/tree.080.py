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
c = mk(width=24, color='truecolor', record=True)
def scn():
    t = Tree(Text("styled", style="magenta"), guide_style='bold red', hide_root=True)
    n1 = t.add(JSON('{"k": [1, 2]}'), guide_style='bold red')
    n2 = t.add("[b]bold[/b] and [i]italic[/i]")
    n3 = t.add("beta gamma")
    n4 = n3.add("root")
    n5 = n4.add("x" * 30, style='bold', guide_style='italic magenta')
    n6 = n4.add(Text.from_markup("[b]x[/b] y [green]z[/green]"), style='underline', guide_style='on yellow', highlight=True)
    n7 = n4.add(JSON('{"k": [1, 2]}'), guide_style='bold')
    n8 = n3.add("x" * 30, style='italic cyan', guide_style='bold on white')
    c.print(t)
run('main', scn)
flush(c, 'main')
exported(c, 'rec')
