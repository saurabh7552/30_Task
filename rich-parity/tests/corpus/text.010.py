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
c = mk(width=50, color='truecolor', encoding='ascii')
def scn():
    from rich.style import Style
    t = Text('hello world')
    t.stylize(Style(bold=True), 0, 5)
    t.stylize('red', 6, 11)
    emit('repr', repr(t))
    emit('spans', repr(t.spans))
    emit('str', str(t.spans[0]))
run('main', scn)
flush(c, 'main')
