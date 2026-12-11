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
c = mk(width=16, color='truecolor', legacy_windows=True)
CYC = []
CYC.append(CYC)
import rich
rich._console = c
def scn():
    rich.print_json(data={"deep": {"a": {"b": {"c": {"d": {"e": [1, [2, [3]]]}}}}}, "list": list(range(30))}, indent=7, sort_keys=True, ensure_ascii=True, skip_keys=True)
run('main', scn)
flush(c, 'main')
