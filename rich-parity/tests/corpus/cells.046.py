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
from rich.cells import cell_len, get_character_cell_size
def scn():
    for s in ['Ѐ😀҂˿\xa0日', '́→é-', 'Ѐ本❤️😀҂1b-ｱ́b҃', '҃テ́😀', 'テ(日҃→👨\u200d👩', '́҂語 日a҃']:
        emit('len', (cell_len(s), [get_character_cell_size(ch) for ch in s]))
run('main', scn)
