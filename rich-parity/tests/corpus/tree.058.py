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
c = mk(width=16, color='standard')
def scn():
    t = Tree("a long label that is meant to wrap when the available width gets small enough", style='on red', guide_style='blue', hide_root=True)
    n1 = t.add("😀 emoji label", guide_style='dim')
    n2 = n1.add("beta gamma", style='italic cyan', expanded=False)
    n3 = n2.add("é́ combining")
    n4 = n1.add("two\nlines", style='bold', highlight=True)
    n5 = n4.add("[b]bold[/b] and [i]italic[/i]", highlight=True)
    n6 = n1.add(JSON('{"k": [1, 2]}'), style='bold yellow on blue', guide_style='underline', expanded=False)
    n7 = n6.add("[b]bold[/b] and [i]italic[/i]", style='underline')
    n8 = n1.add("root")
    n9 = n8.add("two\nlines", guide_style='bold')
    n10 = n8.add("root", style='underline')
    n11 = n8.add("two\nlines", guide_style='bold on white')
    n12 = n8.add("😀 emoji label", style='bold', highlight=True)
    n13 = t.add("é́ combining", highlight=True)
    n14 = n13.add("x" * 30, style='green', highlight=True)
    n15 = n14.add("[b]bold[/b] and [i]italic[/i]", style='dim')
    n16 = n13.add(":file_folder: folder")
    n17 = n16.add("a long label that is meant to wrap when the available width gets small enough")
    c.print(t)
run('main', scn)
flush(c, 'main')
