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
c = mk(width=40, color='standard')
def scn():
    t = Tree("alpha", expanded=False, hide_root=True)
    n1 = t.add("two\nlines", style='bold', guide_style='dim')
    n2 = n1.add("[red]red[/red] [u]under[/u]", highlight=True)
    n3 = n1.add(Pretty({"a": [1, 2]}))
    n4 = n1.add("beta gamma", guide_style='bold')
    n5 = n1.add("root", guide_style='blue', highlight=True)
    n6 = t.add("alpha", style='bold', guide_style='underline')
    n7 = n6.add("日本語のラベル")
    n8 = t.add("alpha", highlight=True)
    n9 = n8.add("two\nlines", guide_style='bold')
    n10 = n8.add(Text.from_markup("[b]x[/b] y [green]z[/green]"), highlight=True)
    tb = Table('k', 'tree'); tb.add_row('row', t); tb.add_row('x', 'y')
    c.print(tb)
run('main', scn)
flush(c, 'main')
