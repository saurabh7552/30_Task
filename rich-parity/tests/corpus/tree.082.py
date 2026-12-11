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
c = mk(width=60, color='truecolor')
def scn():
    t = Tree("x" * 30, guide_style='dim', hide_root=True)
    t.add("😀 emoji label")
    t.add(Text.from_markup("[b]x[/b] y [green]z[/green]"))
    tb = Table('k', 'tree'); tb.add_row('row', t); tb.add_row('x', 'y')
    c.print(tb)
run('main', scn)
flush(c, 'main')
