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
c = mk(width=60, color='standard', legacy_windows=True, record=True)
def scn():
    t = Tree("beta gamma", guide_style='bold red', highlight=True, hide_root=False)
    n1 = t.add("root", style='underline', guide_style='dim', highlight=True)
    c.print(t)
run('main', scn)
flush(c, 'main')
exported(c, 'rec')
