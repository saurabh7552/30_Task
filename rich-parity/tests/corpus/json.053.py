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
c = mk(width=16, color='truecolor')
CYC = []
CYC.append(CYC)
def scn():
    c.print_json(data={"obj": Thing(), "ok": 1}, indent=2, sort_keys=True, ensure_ascii=False, check_circular=False, default=dflt_fail)
run('main', scn)
flush(c, 'main')
