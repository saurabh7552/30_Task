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
c = mk(width=60, color=None)
def scn():
    t = Tree("a long label that is meant to wrap when the available width gets small enough", guide_style='on yellow', hide_root=True)
    n1 = t.add(Pretty({"a": [1, 2]}))
    n2 = n1.add(Text.from_markup("[b]x[/b] y [green]z[/green]"), style='underline', guide_style='blue')
    n3 = n2.add("[b]bold[/b] and [i]italic[/i]", style='reverse', guide_style='dim')
    n4 = n1.add(JSON('{"k": [1, 2]}'), guide_style='bold')
    n5 = n4.add("[red]red[/red] [u]under[/u]")
    n6 = n4.add("a\nb\nc", style='underline', highlight=True)
    n7 = n1.add("alpha", guide_style='bold')
    n8 = n7.add("😀 emoji label", guide_style='blue')
    n9 = n7.add("root")
    n10 = n7.add(Text("styled", style="magenta"), style='dim', guide_style='bold')
    n11 = t.add("日本語のラベル", guide_style='blue')
    n12 = n11.add("alpha", guide_style='on yellow')
    n13 = n12.add("two\nlines")
    c.print(Panel(t, title='tree'))
run('main', scn)
flush(c, 'main')
