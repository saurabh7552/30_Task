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
c = mk(width=20, color='truecolor', height=14)
from rich.layout import Layout
def scn():
    lay = Layout()
    lay.split_column(Layout(Padding(Text("styled", style="red"), (1, 2)), name='a', size=6), Layout(Panel(Padding(Text("styled", style="red"), (1, 2))), name='b'))
    c.print(lay)
run('main', scn)
flush(c, 'main')
