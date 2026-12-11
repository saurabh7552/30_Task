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
c = mk(width=24, color='truecolor')
def scn():
    t = Tree(":file_folder: folder", guide_style='uu green', highlight=True, hide_root=True)
    n1 = t.add(JSON('{"k": [1, 2]}'), guide_style='bold on white')
    n2 = n1.add("x" * 30)
    n3 = n2.add("https://example.com/a/b 3.14 True None", expanded=False)
    n4 = n3.add(Text("styled", style="magenta"), guide_style='dim', highlight=True)
    n5 = n3.add("[red]red[/red] [u]under[/u]", guide_style='italic magenta')
    n6 = n3.add("[red]red[/red] [u]under[/u]", style='dim', guide_style='italic magenta')
    n7 = n3.add("x" * 30)
    n8 = n2.add(Text.from_markup("[b]x[/b] y [green]z[/green]"), style='bold yellow on blue', guide_style='bold', highlight=True)
    n9 = n8.add("é́ combining")
    n10 = n1.add("a long label that is meant to wrap when the available width gets small enough", guide_style='italic magenta')
    n11 = n10.add("😀 emoji label", guide_style='bold red', highlight=True)
    n12 = n11.add("alpha", highlight=True)
    n13 = n11.add("a\nb\nc", guide_style='underline', highlight=True)
    n14 = n10.add("[b]bold[/b] and [i]italic[/i]", guide_style='underline')
    n15 = n14.add("[red]red[/red] [u]under[/u]", guide_style='on yellow')
    n16 = n14.add(Text("styled", style="magenta"), guide_style='bold')
    n17 = n10.add("alpha")
    n18 = n17.add("[red]red[/red] [u]under[/u]", style='green', guide_style='bold')
    n19 = n17.add("two\nlines")
    n20 = n17.add("[red]red[/red] [u]under[/u]", style='underline')
    n21 = n10.add(JSON('{"k": [1, 2]}'), style='underline')
    n22 = n1.add("日本語のラベル", guide_style='on yellow', highlight=True)
    n23 = n22.add("x" * 30, style='reverse')
    n24 = n23.add("tab\tchar")
    n25 = n22.add(Text.from_markup("[b]x[/b] y [green]z[/green]"))
    n26 = n25.add("alpha", guide_style='bold', highlight=True)
    n27 = n25.add(Text("styled", style="magenta"), guide_style='uu green')
    n28 = n22.add(Text.from_markup("[b]x[/b] y [green]z[/green]"), guide_style='blue')
    n29 = n28.add("two\nlines", guide_style='dim')
    n30 = n28.add(JSON('{"k": [1, 2]}'), guide_style='underline', highlight=True)
    n31 = n28.add("https://example.com/a/b 3.14 True None", guide_style='dim')
    n32 = n22.add(JSON('{"k": [1, 2]}'))
    n33 = n32.add("tab\tchar", style='green', guide_style='blue')
    n34 = n32.add("日本語のラベル", style='on red', highlight=True)
    n35 = n1.add("a\nb\nc", style='dim', highlight=True)
    c.print(t)
    m = Measurement.get(c, c.options, t)
    emit('measure', tuple(m))
run('main', scn)
flush(c, 'main')
