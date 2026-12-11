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
c = mk(width=60, color='truecolor', record=True)
def scn():
    c.print(Columns([JSON.from_data({'a': i, 'b': [i] * 3}, indent=4) for i in range(3)]))
    c.print_json('{"wide": "wwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwww"}', indent=4)
run('main', scn)
flush(c, 'main')
exported(c, 'rec')
