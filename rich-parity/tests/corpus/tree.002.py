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
c = mk(width=60, color=None, legacy_windows=True)
def scn():
    t = Tree("x" * 30)
    n1 = t.add("[b]bold[/b] and [i]italic[/i]", guide_style='on yellow')
    n2 = n1.add("alpha", guide_style='blue', highlight=True)
    n3 = n2.add(":file_folder: folder", expanded=False)
    c.print(Panel(t, title='tree'))
run('main', scn)
flush(c, 'main')
