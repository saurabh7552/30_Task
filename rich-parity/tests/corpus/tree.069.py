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
c = mk(width=30, color='truecolor', legacy_windows=True)
def scn():
    t = Tree("😀 emoji label", style='bold', guide_style='bold', hide_root=False)
    n1 = t.add("two\nlines")
    n2 = n1.add(":file_folder: folder", style='reverse', guide_style='italic magenta')
    n3 = n2.add("beta gamma")
    n4 = n2.add(":file_folder: folder")
    n5 = n2.add(Pretty({"a": [1, 2]}), expanded=False)
    n6 = n2.add("alpha", style='on red')
    n7 = n1.add(JSON('{"k": [1, 2]}'), style='on red', expanded=False)
    n8 = n7.add(Text.from_markup("[b]x[/b] y [green]z[/green]"))
    n9 = n1.add(Pretty({"a": [1, 2]}), style='reverse', expanded=False, highlight=True)
    c.print(t)
run('main', scn)
flush(c, 'main')
