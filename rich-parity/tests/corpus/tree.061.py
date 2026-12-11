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
c = mk(width=40, color='truecolor')
def scn():
    t = Tree("x" * 30, guide_style='dim')
    n1 = t.add("two\nlines", style='underline', guide_style='uu green')
    n2 = n1.add("日本語のラベル", style='italic cyan')
    n3 = n2.add("a\nb\nc", guide_style='italic magenta')
    n4 = n2.add(Pretty({"a": [1, 2]}), style='dim')
    n5 = n1.add("[red]red[/red] [u]under[/u]", style='italic cyan', highlight=True)
    n6 = n5.add(Panel("boxed", expand=False), highlight=True)
    n7 = n5.add("[b]bold[/b] and [i]italic[/i]", guide_style='bold on white')
    n8 = t.add("😀 emoji label")
    n9 = n8.add(":file_folder: folder", guide_style='blue', expanded=False)
    n10 = n9.add("a\nb\nc", style='on red', guide_style='on yellow', highlight=True)
    n11 = n9.add(":file_folder: folder", highlight=True)
    n12 = n9.add(Text("styled", style="magenta"), style='dim', expanded=False, highlight=True)
    n13 = n9.add(Panel("boxed", expand=False), style='dim', guide_style='dim', highlight=True)
    n14 = n8.add("😀 emoji label")
    n15 = n8.add("[red]red[/red] [u]under[/u]", highlight=True)
    n16 = n15.add(JSON('{"k": [1, 2]}'), guide_style='blue')
    n17 = n15.add("two\nlines", guide_style='underline', expanded=False)
    n18 = n8.add("alpha")
    n19 = n18.add("[b]bold[/b] and [i]italic[/i]")
    n20 = n18.add("two\nlines", expanded=False)
    n21 = n18.add("[b]bold[/b] and [i]italic[/i]", highlight=True)
    n22 = t.add(Text.from_markup("[b]x[/b] y [green]z[/green]"), guide_style='bold')
    n23 = n22.add("alpha", expanded=False)
    n24 = n23.add(Pretty({"a": [1, 2]}))
    n25 = n23.add(Text.from_markup("[b]x[/b] y [green]z[/green]"))
    n26 = n22.add("[b]bold[/b] and [i]italic[/i]")
    n27 = t.add("[red]red[/red] [u]under[/u]", guide_style='bold', highlight=True)
    n28 = n27.add(Text("styled", style="magenta"))
    n29 = n28.add(Text.from_markup("[b]x[/b] y [green]z[/green]"), style='on red', highlight=True)
    c.print(t)
    m = Measurement.get(c, c.options, t)
    emit('measure', tuple(m))
run('main', scn)
flush(c, 'main')
