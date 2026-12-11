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
c = mk(width=16, color=None)
def scn():
    t = Tree("alpha", hide_root=False)
    n1 = t.add(":file_folder: folder")
    n2 = n1.add("[red]red[/red] [u]under[/u]", style='reverse', highlight=True)
    n3 = n2.add(Text.from_markup("[b]x[/b] y [green]z[/green]"))
    n4 = n1.add("é́ combining", style='underline')
    n5 = n4.add("root", guide_style='blue')
    n6 = n1.add("tab\tchar")
    n7 = n1.add("a long label that is meant to wrap when the available width gets small enough", highlight=True)
    n8 = n7.add("é́ combining", guide_style='dim', highlight=True)
    n9 = n7.add(Text.from_markup("[b]x[/b] y [green]z[/green]"), highlight=True)
    n10 = n7.add(Text.from_markup("[b]x[/b] y [green]z[/green]"), guide_style='uu green', expanded=False, highlight=True)
    n11 = n7.add("x" * 30)
    n12 = t.add(Text.from_markup("[b]x[/b] y [green]z[/green]"), guide_style='underline')
    n13 = n12.add(":file_folder: folder", expanded=False)
    n14 = n13.add(JSON('{"k": [1, 2]}'), guide_style='italic magenta')
    n15 = n12.add("[b]bold[/b] and [i]italic[/i]")
    n16 = n15.add("日本語のラベル")
    n17 = n15.add(JSON('{"k": [1, 2]}'))
    c.print(t)
run('main', scn)
flush(c, 'main')
