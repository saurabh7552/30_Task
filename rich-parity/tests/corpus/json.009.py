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
c = mk(width=40, color='truecolor')
CYC = []
CYC.append(CYC)
def scn():
    c.print(JSON.from_data({1: "int", 2.5: "float", True: "bool", None: "none", "s": "str"}, indent=1, highlight=True, default=dflt_fail))
run('main', scn)
flush(c, 'main')
