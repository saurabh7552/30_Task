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
c = mk(width=60, color=None, legacy_windows=True)
def scn():
    c.print('x' * 100, overflow='ellipsis', no_wrap=True)
    c.print('word ' * 30, justify='full')
run('main', scn)
flush(c, 'main')
