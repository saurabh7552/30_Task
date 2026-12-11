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
c = mk(width=80, color='256', encoding='ascii', legacy_windows=True)
def scn():
    t = Tree("[b]bold[/b] and [i]italic[/i]", hide_root=True)
    t.add("https://example.com/a/b 3.14 True None")
    t.add("https://example.com/a/b 3.14 True None", style='green', guide_style='bold on white')
    c.print(t)
run('main', scn)
flush(c, 'main')
