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
c = mk(width=20, color='standard', legacy_windows=True)
def scn():
    t = Text.from_markup('[rgb(10,20,30)]rgb[/rgb(10,20,30)] x\na [link=http://x.y]link[/link] b')
    t.stylize('underline', 2, 9)
    t.stylize('on green', 5, 5)
    for part in t.divide([1, 17, 20]):
        emit('part', (part.plain, repr(part.spans)))
    for line in t.split('\n'):
        emit('line', (line.plain, repr(line.spans)))
    w = t.wrap(c, 12)
    emit('wrap', [(l.plain, repr(l.spans)) for l in w])
run('main', scn)
flush(c, 'main')
