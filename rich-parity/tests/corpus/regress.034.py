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
c = mk(width=40, color=None, record=True)
def scn():
    from rich.color import Color
    for name in ('red', '#336699', 'color(100)', 'bright_green', 'default'):
        col = Color.parse(name)
        emit('color', (col.name, col.type.name, str(col.get_truecolor())))
run('main', scn)
flush(c, 'main')
exported(c, 'rec')
