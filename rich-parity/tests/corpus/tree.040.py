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
c = mk(width=60, color='truecolor')
def scn():
    t = Tree("a long label that is meant to wrap when the available width gets small enough", highlight=True, hide_root=True)
    n1 = t.add("x" * 30)
    n2 = n1.add("beta gamma", guide_style='bold')
    n3 = n2.add("beta gamma", style='bold yellow on blue')
    n4 = n2.add("root", guide_style='bold on white')
    n5 = t.add(Panel("boxed", expand=False))
    n6 = n5.add("[b]bold[/b] and [i]italic[/i]", style='on red', guide_style='bold on white')
    n7 = n6.add("a long label that is meant to wrap when the available width gets small enough", style='underline', expanded=False)
    n8 = n6.add("alpha", expanded=False)
    n9 = n5.add("x" * 30, style='on red')
    n10 = n9.add(":file_folder: folder", style='dim')
    n11 = n5.add("[red]red[/red] [u]under[/u]", style='dim', guide_style='uu green', highlight=True)
    n12 = n11.add("😀 emoji label")
    n13 = n5.add("日本語のラベル")
    n14 = n13.add(Panel("boxed", expand=False), expanded=False)
    n15 = n13.add(Text.from_markup("[b]x[/b] y [green]z[/green]"), guide_style='italic magenta')
    c.print(t)
run('main', scn)
flush(c, 'main')
