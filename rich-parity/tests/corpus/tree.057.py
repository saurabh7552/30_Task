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
c = mk(width=60, color='truecolor', encoding='ascii')
def scn():
    t = Tree("日本語のラベル", style='underline', hide_root=False)
    n1 = t.add("é́ combining")
    n2 = n1.add("[red]red[/red] [u]under[/u]", guide_style='on yellow')
    n3 = n2.add("日本語のラベル", highlight=True)
    n4 = n1.add(Panel("boxed", expand=False), guide_style='italic magenta')
    n5 = n4.add("root", style='dim')
    n6 = n4.add("[red]red[/red] [u]under[/u]", expanded=False)
    n7 = n4.add(Pretty({"a": [1, 2]}), style='bold', guide_style='bold red')
    n8 = n1.add("root", guide_style='bold red')
    n9 = n1.add("root", guide_style='on yellow', expanded=False)
    n10 = n9.add("alpha", guide_style='blue', highlight=True)
    n11 = n9.add("[b]bold[/b] and [i]italic[/i]")
    n12 = t.add(Text("styled", style="magenta"), guide_style='dim', expanded=False)
    n13 = n12.add("beta gamma")
    n14 = n13.add("a\nb\nc")
    n15 = n13.add(Text("styled", style="magenta"))
    n16 = n13.add("😀 emoji label", guide_style='italic magenta')
    n17 = t.add(JSON('{"k": [1, 2]}'), guide_style='bold')
    n18 = n17.add("日本語のラベル", guide_style='bold')
    c.print(Panel(t, title='tree'))
run('main', scn)
flush(c, 'main')
