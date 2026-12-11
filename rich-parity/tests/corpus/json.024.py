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
c = mk(width=24, color=None)
CYC = []
CYC.append(CYC)
def scn():
    c.print(Panel(JSON('{"a": 1, "b": [1, 2, 3], "c": {"d": null, "e": true}}', indent=None)))
    tb = Table('j'); tb.add_row(JSON('{"a": 1, "b": [1, 2, 3], "c": {"d": null, "e": true}}', indent=None)); c.print(tb)
run('main', scn)
flush(c, 'main')
