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
    t = Tree(JSON('{"k": [1, 2]}'), guide_style='bold on white', hide_root=False)
    n1 = t.add("[b]bold[/b] and [i]italic[/i]")
    n2 = n1.add("alpha", style='green', highlight=True)
    n3 = n1.add("tab\tchar", guide_style='uu green', highlight=True)
    n4 = n1.add("two\nlines")
    n5 = t.add("😀 emoji label", highlight=True)
    n6 = n5.add("alpha", guide_style='uu green')
    n7 = t.add("root", style='green', guide_style='dim')
    c.print(t)
run('main', scn)
flush(c, 'main')
