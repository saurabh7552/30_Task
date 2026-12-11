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
import os, tempfile
c = mk(width=70, color='truecolor', record=True)
def scn():
    c.rule('\u2500 rule \u2500')
    t = Tree('root \u2192', hide_root=False); t.add('<leaf> &').add('\u00fc'); c.print(t)
    c.print(Text.from_ansi('\x1b[1;31mred bold\x1b[0m <tag>'))
run('main', scn)
flush(c, 'main')
exported(c, 'rec')
d = tempfile.mkdtemp()
p = os.path.join(d, 'out.html')
run('save', lambda: c.save_html(p, inline_styles=True))
emit('saved', open(p, 'rb').read().decode('utf-8'))
p2 = os.path.join(d, 'out.txt')
run('save text', lambda: c.save_text(p2, styles=False))
emit('saved text', open(p2, 'rb').read().decode('utf-8'))
