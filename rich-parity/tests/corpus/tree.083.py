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
c = mk(width=20, color='256')
def scn():
    t = Tree("beta gamma", style='reverse', guide_style='bold', highlight=True, hide_root=True)
    n1 = t.add(Pretty({"a": [1, 2]}))
    n2 = t.add(":file_folder: folder")
    n3 = n2.add("alpha", style='green', highlight=True)
    n4 = n2.add("[b]bold[/b] and [i]italic[/i]", guide_style='bold')
    n5 = n2.add("[red]red[/red] [u]under[/u]", guide_style='uu green')
    n6 = n5.add("beta gamma")
    n7 = n6.add(JSON('{"k": [1, 2]}'))
    n8 = n6.add(":file_folder: folder", guide_style='bold')
    n9 = n6.add(JSON('{"k": [1, 2]}'))
    n10 = n6.add("日本語のラベル", style='green')
    n11 = n5.add("two\nlines", style='bold yellow on blue', guide_style='italic magenta')
    n12 = n2.add("alpha")
    n13 = n12.add("beta gamma", style='dim')
    n14 = n13.add("tab\tchar")
    n15 = n13.add("root", guide_style='italic magenta', expanded=False)
    n16 = n13.add("alpha", style='dim', guide_style='blue')
    n17 = n13.add("two\nlines", style='green', highlight=True)
    n18 = n12.add("日本語のラベル", guide_style='bold red')
    n19 = n18.add("[red]red[/red] [u]under[/u]", style='underline', expanded=False)
    n20 = n18.add("é́ combining", guide_style='italic magenta')
    c.print(t)
run('main', scn)
flush(c, 'main')
