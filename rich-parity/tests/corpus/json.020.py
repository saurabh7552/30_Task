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
c = mk(width=80, color='truecolor')
CYC = []
CYC.append(CYC)
import rich
rich._console = c
def scn():
    rich.print_json(data="scalar é", indent=None, ensure_ascii=True, skip_keys=True, check_circular=False)
run('main', scn)
flush(c, 'main')
