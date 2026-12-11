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
c = mk(width=16, color=None, encoding='ascii', record=True)
def scn():
    t = Tree("日本語のラベル", guide_style='italic magenta')
    n1 = t.add("tab\tchar")
    n2 = n1.add("beta gamma", expanded=False)
    n3 = n2.add(Text("styled", style="magenta"), style='dim')
    n4 = n1.add("é́ combining", guide_style='italic magenta')
    n5 = n4.add("a\nb\nc", style='bold', guide_style='on yellow', highlight=True)
    n6 = n4.add(Panel("boxed", expand=False), guide_style='underline')
    c.print(Columns([t, 'beta', t]))
run('main', scn)
flush(c, 'main')
exported(c, 'rec')
