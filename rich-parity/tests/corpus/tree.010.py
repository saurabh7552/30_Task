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
c = mk(width=60, color='truecolor', legacy_windows=True)
def scn():
    t = Tree("two\nlines", highlight=True, hide_root=False)
    n1 = t.add("beta gamma", guide_style='dim')
    n2 = n1.add(Text("styled", style="magenta"), highlight=True)
    n3 = n1.add(Text.from_markup("[b]x[/b] y [green]z[/green]"))
    n4 = n1.add("tab\tchar")
    n5 = t.add("😀 emoji label", style='bold', guide_style='bold red')
    n6 = n5.add("beta gamma", style='dim')
    n7 = n5.add("a\nb\nc", guide_style='underline')
    n8 = n5.add("tab\tchar", guide_style='bold on white')
    n9 = n5.add("a\nb\nc")
    c.print(t)
    m = Measurement.get(c, c.options, t)
    emit('measure', tuple(m))
run('main', scn)
flush(c, 'main')
