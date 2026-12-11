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
c = mk(width=4, color=None)
def scn():
    c.print(Text('❤️한👨\u200d👩 Ѐ' + ' ' + ' ｱ👨\u200d👩한(\xa0😀 (b語한'), overflow='fold')
    c.print(Text('❤️한👨\u200d👩 Ѐ', no_wrap=True), overflow='fold')
run('main', scn)
flush(c, 'main')
