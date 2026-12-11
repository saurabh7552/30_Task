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
c = mk(width=20, color='standard')
def scn():
    tb = Table('h', 'x', box=box.ASCII)
    tb.add_row('(Ѐ1テ1҂\xa0 \xa0', 'Ѐ→テ😀Z 本')
    tb.add_row('😀́', '(Ѐ1テ1҂\xa0 \xa0')
    c.print(tb)
run('main', scn)
flush(c, 'main')
