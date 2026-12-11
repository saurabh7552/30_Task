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
    for s in ['Ѐ-҃҃Ѐ語1', '😀1日日Ѐ日Z日-→', '\u200b1ｗ\u200b😀本҃1Z👨\u200d👩😀҂', 'b', '(\xa0❤️a˿(한(҂👨\u200d👩\u200b', 'ｱ日́(҃❤️👨\u200d👩́한\u200bZ҃']:
        emit('len', (cell_len(s), [get_character_cell_size(ch) for ch in s]))
run('main', scn)
