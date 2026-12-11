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
c = mk(width=40, color='truecolor', height=14)
def scn():
    lines = c.render_lines(Padding(Text("styled", style="red"), (2, 1, 2, 1), style='on blue'), c.options.update_dimensions(24, 4), pad=True)
    emit('lines', [[(s.text, str(s.style)) for s in line] for line in lines])
run('main', scn)
flush(c, 'main')
