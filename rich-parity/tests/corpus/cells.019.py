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
c = mk(width=3, color=None)
def scn():
    c.print(Text('本→' + ' ' + 'b́テ˿ \u200bЀ😀҂҃語'), overflow='fold')
    c.print(Text('本→', no_wrap=True), overflow='fold')
run('main', scn)
flush(c, 'main')
