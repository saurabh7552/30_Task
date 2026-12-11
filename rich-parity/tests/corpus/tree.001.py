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
c = mk(width=16, color='truecolor', record=True)
def scn():
    t = Tree("[b]bold[/b] and [i]italic[/i]")
    n1 = t.add("[b]bold[/b] and [i]italic[/i]", highlight=True)
    n2 = n1.add("é́ combining", style='bold yellow on blue', guide_style='on yellow', expanded=False, highlight=True)
    n3 = n1.add(Panel("boxed", expand=False), style='italic cyan')
    n4 = t.add("a\nb\nc", style='on red', guide_style='blue')
    n5 = n4.add(Panel("boxed", expand=False), style='reverse', guide_style='dim', highlight=True)
    n6 = t.add("a long label that is meant to wrap when the available width gets small enough", guide_style='underline')
    n7 = t.add("x" * 30)
    n8 = n7.add(JSON('{"k": [1, 2]}'))
    n9 = n7.add(JSON('{"k": [1, 2]}'), style='bold yellow on blue')
    t.hide_root = True
    c.print(t)
run('main', scn)
flush(c, 'main')
exported(c, 'rec')
