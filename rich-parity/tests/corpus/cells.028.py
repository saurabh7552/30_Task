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
    for s in ['→́テ', '˿❤️ｱ-日҃한é→', ' 1→a\xa0日҃ ҂😀テé', '😀', '( ｗ-', '한҂a1 ҃語テ́(҂ ']:
        emit('len', (cell_len(s), [get_character_cell_size(ch) for ch in s]))
run('main', scn)
