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
c = mk(width=16, color='256', record=True)
def scn():
    t = Tree("root")
    n1 = t.add("a long label that is meant to wrap when the available width gets small enough", style='on red')
    n2 = n1.add(Pretty({"a": [1, 2]}))
    n3 = n2.add("[red]red[/red] [u]under[/u]")
    n4 = n2.add("[b]bold[/b] and [i]italic[/i]", guide_style='bold red')
    n5 = n2.add(Panel("boxed", expand=False), style='reverse', highlight=True)
    n6 = n1.add(Pretty({"a": [1, 2]}), style='on red', guide_style='blue', expanded=False)
    n7 = n1.add(Pretty({"a": [1, 2]}), style='italic cyan', highlight=True)
    n8 = n7.add("two\nlines", guide_style='blue')
    n9 = n7.add("x" * 30, guide_style='bold red')
    n10 = n1.add("[red]red[/red] [u]under[/u]")
    n11 = n10.add(Pretty({"a": [1, 2]}), style='bold')
    n12 = n10.add("root")
    c.print(t)
    m = Measurement.get(c, c.options, t)
    emit('measure', tuple(m))
run('main', scn)
flush(c, 'main')
exported(c, 'rec')
