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
def scn():
    seg = Segment('語ｗbｱ\xa0👨\u200d👩˿b˿abé日日', __import__('rich.style').style.Style(bold=True))
    for n in range(0, seg.cell_length + 3):
        a, b = seg.split_cells(n)
        emit('split %d' % n, (a.text, b.text, str(a.style), str(b.style)))
    emit('cut', [[(x.text) for x in line] for line in Segment.split_and_crop_lines([seg, Segment('\n'), seg], 5)])
run('main', scn)
