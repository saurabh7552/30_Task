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
c = mk(width=30, color='standard', record=True)
def scn():
    t = Tree("two\nlines", style='bold', guide_style='uu green')
    n1 = t.add("x" * 30, guide_style='bold on white')
    n2 = t.add("日本語のラベル", highlight=True)
    n3 = n2.add(Text("styled", style="magenta"))
    n4 = n2.add("alpha", guide_style='italic magenta')
    n5 = n2.add("é́ combining", guide_style='underline')
    c.print(Panel(t, title='tree'))
run('main', scn)
flush(c, 'main')
exported(c, 'rec')
