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
c = mk(width=24, color='standard', encoding='ascii')
def scn():
    t = Tree("日本語のラベル", guide_style='italic magenta')
    n1 = t.add(Text("styled", style="magenta"), guide_style='italic magenta', expanded=False)
    n2 = n1.add("[red]red[/red] [u]under[/u]", style='bold', expanded=False, highlight=True)
    n3 = n2.add("😀 emoji label", style='underline')
    n4 = n1.add("[b]bold[/b] and [i]italic[/i]", guide_style='bold')
    n5 = t.add("[red]red[/red] [u]under[/u]", guide_style='uu green')
    n6 = n5.add("tab\tchar")
    n7 = n6.add("a\nb\nc", highlight=True)
    n8 = n6.add(":file_folder: folder", style='underline', guide_style='italic magenta')
    c.print(t)
run('main', scn)
flush(c, 'main')
