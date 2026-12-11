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
c = mk(width=16, color='standard', record=True)
def scn():
    t = Tree("tab\tchar", style='on red', guide_style='italic magenta', expanded=False)
    n1 = t.add("alpha", guide_style='underline')
    n2 = t.add("😀 emoji label", style='bold yellow on blue')
    n3 = n2.add(Text.from_markup("[b]x[/b] y [green]z[/green]"), expanded=False)
    n4 = n3.add("日本語のラベル", guide_style='bold on white')
    n5 = n3.add("😀 emoji label", highlight=True)
    n6 = n3.add(Panel("boxed", expand=False), style='underline', guide_style='bold on white')
    n7 = n3.add("tab\tchar", style='reverse', guide_style='underline')
    n8 = n2.add("[red]red[/red] [u]under[/u]")
    n9 = n8.add(Panel("boxed", expand=False), guide_style='bold on white')
    n10 = n8.add("two\nlines")
    n11 = n2.add(Text.from_markup("[b]x[/b] y [green]z[/green]"), style='dim')
    tb = Table('k', 'tree'); tb.add_row('row', t); tb.add_row('x', 'y')
    c.print(tb)
run('main', scn)
flush(c, 'main')
exported(c, 'rec')
