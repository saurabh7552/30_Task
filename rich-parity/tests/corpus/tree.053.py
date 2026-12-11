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
c = mk(width=30, color='truecolor', record=True)
def scn():
    t = Tree("é́ combining")
    n1 = t.add("beta gamma", guide_style='bold', expanded=False)
    n2 = n1.add("alpha")
    n3 = n1.add("[b]bold[/b] and [i]italic[/i]", style='bold')
    n4 = n1.add("tab\tchar", style='italic cyan', guide_style='bold')
    n5 = n1.add("beta gamma")
    c.print(t)
run('main', scn)
flush(c, 'main')
exported(c, 'rec')
