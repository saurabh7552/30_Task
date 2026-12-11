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
    t = Tree("日本語のラベル")
    n1 = t.add("[b]bold[/b] and [i]italic[/i]", expanded=False)
    n2 = t.add(Pretty({"a": [1, 2]}))
    n3 = n2.add("[b]bold[/b] and [i]italic[/i]", guide_style='dim')
    n4 = n3.add(JSON('{"k": [1, 2]}'))
    n5 = n3.add(":file_folder: folder", guide_style='dim')
    n6 = n3.add("tab\tchar")
    n7 = n2.add("😀 emoji label", style='bold')
    n8 = n7.add("two\nlines")
    n9 = n7.add("[red]red[/red] [u]under[/u]")
    n10 = n7.add(JSON('{"k": [1, 2]}'), highlight=True)
    n11 = n7.add(Panel("boxed", expand=False), guide_style='uu green', highlight=True)
    n12 = n2.add(Panel("boxed", expand=False))
    n13 = n12.add("a long label that is meant to wrap when the available width gets small enough")
    n14 = n12.add("a\nb\nc", style='dim')
    n15 = n2.add("tab\tchar", guide_style='uu green', expanded=False)
    n16 = n15.add("x" * 30)
    c.print(t)
    m = Measurement.get(c, c.options, t)
    emit('measure', tuple(m))
run('main', scn)
flush(c, 'main')
