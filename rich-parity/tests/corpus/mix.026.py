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
c = mk(width=80, color='truecolor', record=True)
def scn():
    t = Tree(RStr(), hide_root=False)
    t.add(RHead())
    t.add(RPanel())
    n = t.add(Same(2))
    n.add(Ping())
    c.print(t)
    tb = Table('a')
    tb.add_row(RHeadStr())
    c.print(tb)
run('main', scn)
flush(c, 'main')
exported(c, 'rec')
