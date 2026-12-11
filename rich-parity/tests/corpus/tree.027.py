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
c = mk(width=60, color='256')
def scn():
    t = Tree("beta gamma")
    n1 = t.add(Text.from_markup("[b]x[/b] y [green]z[/green]"), style='underline', expanded=False, highlight=True)
    n2 = n1.add("beta gamma", style='italic cyan')
    n3 = n2.add("a\nb\nc", style='italic cyan')
    n4 = n2.add("two\nlines", guide_style='underline')
    n5 = t.add(JSON('{"k": [1, 2]}'))
    n6 = n5.add("a long label that is meant to wrap when the available width gets small enough", style='reverse', expanded=False, highlight=True)
    n7 = n6.add("x" * 30, guide_style='blue')
    n8 = n6.add("a long label that is meant to wrap when the available width gets small enough", expanded=False)
    n9 = n6.add(JSON('{"k": [1, 2]}'))
    c.print(Columns([t, 'beta', t]))
run('main', scn)
flush(c, 'main')
