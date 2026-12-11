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
c = mk(width=30, color='truecolor')
def scn():
    t = Tree(Pretty({"a": [1, 2]}), style='underline', guide_style='bold red', expanded=False)
    n1 = t.add("two\nlines", style='bold yellow on blue', guide_style='uu green', expanded=False)
    n2 = n1.add("a\nb\nc")
    n3 = n1.add("tab\tchar")
    c.print(t)
    m = Measurement.get(c, c.options, t)
    emit('measure', tuple(m))
run('main', scn)
flush(c, 'main')
