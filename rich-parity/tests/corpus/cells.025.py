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
    t = Text('\u200b👨\u200d👩1-한😀\u200b日(❤️\u200bｗ→Ѐ', style='red')
    emit('trunc', repr(t.plain))
    t.truncate(6, overflow='crop')
    emit('truncated', (t.plain, t.cell_len))
    t2 = Text('\u200b👨\u200d👩1-한😀\u200b日(❤️\u200bｗ→Ѐ')
    t2.truncate(6, overflow='ellipsis', pad=True)
    emit('padded', (t2.plain, t2.cell_len))
run('main', scn)
