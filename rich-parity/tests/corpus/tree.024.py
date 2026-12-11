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
c = mk(width=60, color='256', encoding='ascii', record=True)
def scn():
    t = Tree("日本語のラベル", hide_root=False)
    t.add("a long label that is meant to wrap when the available width gets small enough")
    t.add("alpha")
    c.print(Group('before', t, 'after'))
run('main', scn)
flush(c, 'main')
exported(c, 'rec')
