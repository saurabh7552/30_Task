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
c = mk(width=60, color='256')
def scn():
    c.print(Text.from_markup("[green]g[/green] t"), Text("end", justify="right"), justify='left', no_wrap=True, sep='\n')
run('main', scn)
flush(c, 'main')
