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
c = mk(width=30, color='standard', encoding='ascii', record=True)
def scn():
    t = Tree("tab\tchar", hide_root=False)
    n1 = t.add("alpha", style='reverse')
    n2 = n1.add("https://example.com/a/b 3.14 True None", style='underline', guide_style='italic magenta')
    n3 = n2.add("é́ combining", guide_style='dim')
    n4 = n1.add("root", guide_style='uu green', highlight=True)
    tb = Table('k', 'tree'); tb.add_row('row', t); tb.add_row('x', 'y')
    c.print(tb)
run('main', scn)
flush(c, 'main')
exported(c, 'rec')
