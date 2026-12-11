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
c = mk(width=40, color='truecolor', record=True)
def scn():
    t = Tree(Text.from_markup("[b]x[/b] y [green]z[/green]"), style='on red', expanded=False, hide_root=True)
    n1 = t.add("alpha")
    n2 = n1.add("😀 emoji label", style='green', guide_style='italic magenta')
    n3 = n1.add("root", highlight=True)
    n4 = n1.add("x" * 30)
    n5 = n1.add("a\nb\nc", style='green', expanded=False)
    n6 = t.add("x" * 30)
    n7 = n6.add(JSON('{"k": [1, 2]}'))
    n8 = n6.add("[b]bold[/b] and [i]italic[/i]")
    c.print(t)
run('main', scn)
flush(c, 'main')
exported(c, 'rec')
