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
c = mk(width=40, color='256')
CYC = []
CYC.append(CYC)
def scn():
    c.print_json([1, 2], indent='', sort_keys=True, ensure_ascii=True, skip_keys=True, allow_nan=False)
run('main', scn)
flush(c, 'main')
