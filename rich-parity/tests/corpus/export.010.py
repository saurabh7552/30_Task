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
c = mk(width=50, color='256', record=True)
def scn():
    t = Tree('root \u2192', hide_root=False); t.add('<leaf> &').add('\u00fc'); c.print(t)
    c.rule('\u2500 rule \u2500')
    c.print('caf\u00e9 <b>&amp;</b> \u65e5\u672c\u8a9e \U0001f600 "quotes" it\'s')
    tb = Table('\u00e9', '<x>'); tb.add_row('\u65e5\u672c', 'a&b'); c.print(tb)
run('main', scn)
flush(c, 'main')
exported(c, 'rec')
d = tempfile.mkdtemp()
p = os.path.join(d, 'out.html')
run('save', lambda: c.save_html(p, inline_styles=True))
emit('saved', open(p, 'rb').read().decode('utf-8'))
p2 = os.path.join(d, 'out.txt')
run('save text', lambda: c.save_text(p2, styles=True))
emit('saved text', open(p2, 'rb').read().decode('utf-8'))
