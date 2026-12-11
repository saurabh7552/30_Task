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
c = mk(width=20, color='truecolor')
def scn():
    t = Tree("😀 emoji label", hide_root=True)
    n1 = t.add("[b]bold[/b] and [i]italic[/i]", style='reverse', guide_style='dim')
    n2 = n1.add("beta gamma", style='underline')
    n3 = n1.add("https://example.com/a/b 3.14 True None", guide_style='bold', highlight=True)
    n4 = n3.add(":file_folder: folder", expanded=False)
    n5 = n3.add("日本語のラベル")
    c.print(t)
run('main', scn)
flush(c, 'main')
