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
    t = Text.from_markup('[b]nested [i]deep [u]deeper[/u][/i][/b]')
    emit('markup', repr(t.markup))
    t2 = Text.from_markup(t.markup)
    emit('round', (t2.plain == t.plain, [(s.start, s.end, str(s.style)) for s in t2.spans]))
    t3 = Text('plain [x] text', style='red')
    t3.stylize('bold', 1, 4)
    t3.stylize('on red', 2, 6)
    emit('markup2', repr(t3.markup))
    c.print(t3)
run('main', scn)
flush(c, 'main')
