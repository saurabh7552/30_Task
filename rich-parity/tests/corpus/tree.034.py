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
c = mk(width=40, color='truecolor', legacy_windows=True)
def scn():
    t = Tree("x" * 30, guide_style='bold', hide_root=True)
    n1 = t.add(Panel("boxed", expand=False), style='green', expanded=False)
    n2 = n1.add("two\nlines")
    n3 = n2.add(Pretty({"a": [1, 2]}), style='on red', guide_style='bold')
    n4 = t.add("a\nb\nc", guide_style='blue')
    n5 = n4.add("é́ combining")
    n6 = n5.add(":file_folder: folder", guide_style='bold red', highlight=True)
    n7 = n5.add(Panel("boxed", expand=False))
    n8 = n4.add(JSON('{"k": [1, 2]}'), style='underline', highlight=True)
    n9 = n8.add("é́ combining")
    n10 = n8.add("😀 emoji label", style='green')
    n11 = t.add("x" * 30, style='bold', expanded=False, highlight=True)
    n12 = n11.add(Text("styled", style="magenta"), style='on red')
    n13 = n11.add("é́ combining", expanded=False)
    n14 = n13.add(JSON('{"k": [1, 2]}'), style='underline', guide_style='bold red', expanded=False, highlight=True)
    n15 = n13.add(Panel("boxed", expand=False), style='on red', guide_style='on yellow')
    n16 = n11.add("https://example.com/a/b 3.14 True None")
    n17 = n16.add(JSON('{"k": [1, 2]}'), highlight=True)
    n18 = n16.add("tab\tchar", guide_style='uu green')
    n19 = n16.add("[red]red[/red] [u]under[/u]", guide_style='bold on white', highlight=True)
    n20 = n16.add("é́ combining")
    n21 = n11.add("[red]red[/red] [u]under[/u]", style='bold')
    c.print(t)
    m = Measurement.get(c, c.options, t)
    emit('measure', tuple(m))
run('main', scn)
flush(c, 'main')
