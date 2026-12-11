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
from rich.cells import set_cell_size, cell_len
def scn():
    s = 'aéé\u200b→b한\u200bテ→-'
    for n in range(0, cell_len(s) + 3):
        emit('set %d' % n, repr(set_cell_size(s, n)))
run('main', scn)
