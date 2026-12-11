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
obj = Ang(2.5, name=[1, deque([deque(['text', 'a longer string value that is not so short', 'a longer string value that is not so short'])]), 1])
def scn():
    pprint(obj, console=c, max_depth=4, max_length=1)
run('main', scn)
flush(c, 'main')
