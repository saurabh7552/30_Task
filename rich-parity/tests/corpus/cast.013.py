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
c = mk(width=20, color='truecolor', legacy_windows=True)
def scn():
    for o in (RMid(),):
        segs = list(c.render(o))
        emit('render', [(s.text, str(s.style)) for s in segs])
run('main', scn)
flush(c, 'main')
