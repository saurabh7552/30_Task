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
c = mk(width=80, color='truecolor', encoding='ascii')
CYC = []
CYC.append(CYC)
def scn():
    c.print_json(data={"b": 2, "a": 1, "C": 3, "1": {"z": 1, "y": 2}}, indent='→ ', highlight=False, default=dflt_repr)
run('main', scn)
flush(c, 'main')
