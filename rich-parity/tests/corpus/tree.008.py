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
c = mk(width=40, color='truecolor')
def scn():
    t = Tree("beta gamma", style='underline', guide_style='bold on white', hide_root=True)
    n1 = t.add("a\nb\nc", style='reverse', guide_style='blue', expanded=False)
    n2 = t.add("a long label that is meant to wrap when the available width gets small enough", style='bold yellow on blue', guide_style='on yellow')
    n3 = n2.add("é́ combining", guide_style='bold red')
    n4 = n2.add("beta gamma", guide_style='italic magenta')
    n5 = n4.add("alpha", highlight=True)
    n6 = n4.add("x" * 30)
    tb = Table('k', 'tree'); tb.add_row('row', t); tb.add_row('x', 'y')
    c.print(tb)
run('main', scn)
flush(c, 'main')
