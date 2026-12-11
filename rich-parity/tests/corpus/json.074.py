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
c = mk(width=80, color='standard', encoding='ascii', record=True)
CYC = []
CYC.append(CYC)
def scn():
    c.print_json('{"nested": {"l1": {"l2": {"l3": {"l4": [1, [2, [3, [4]]]]}}}}}', indent=3)
run('main', scn)
flush(c, 'main')
exported(c, 'rec')
