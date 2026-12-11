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
def scn():
    from rich.syntax import Syntax
    c.print(Syntax('def f(x):\n    return x + 1  # hi\n', 'python', line_numbers=True, theme='monokai'))
run('main', scn)
flush(c, 'main')
