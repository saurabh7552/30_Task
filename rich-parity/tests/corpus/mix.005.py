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
    t = Tree('root', hide_root=True)
    a = t.add('alpha\nline2', guide_style='bold red')
    a.add('a1')
    a.add('a2')
    t.add('beta')
    tb = Table('name', Column('tree', vertical='bottom'), Column('json', vertical='middle'), show_lines=True)
    tb.add_row('x', t, JSON('{"k": [1, 2, {"z": null}]}', indent='..'))
    tb.add_row('y', 'short', 'one')
    c.print(tb)
run('main', scn)
flush(c, 'main')
exported(c, 'rec')
