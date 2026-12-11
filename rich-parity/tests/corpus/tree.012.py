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
c = mk(width=20, color='truecolor', encoding='ascii')
def scn():
    t = Tree("😀 emoji label", guide_style='bold red', highlight=True, hide_root=False)
    n1 = t.add("tab\tchar", highlight=True)
    n2 = n1.add("tab\tchar", guide_style='bold red')
    n3 = n2.add("root")
    n4 = n2.add("[red]red[/red] [u]under[/u]", guide_style='on yellow')
    n5 = t.add("beta gamma", guide_style='on yellow')
    n6 = t.add("a long label that is meant to wrap when the available width gets small enough")
    n7 = n6.add(Panel("boxed", expand=False))
    n8 = n7.add("tab\tchar", highlight=True)
    n9 = n7.add("tab\tchar", style='italic cyan')
    n10 = n7.add(Pretty({"a": [1, 2]}), guide_style='uu green', highlight=True)
    n11 = n7.add("tab\tchar", style='reverse', guide_style='blue')
    n12 = t.add("日本語のラベル", style='dim', highlight=True)
    c.print(Panel(t, title='tree'))
run('main', scn)
flush(c, 'main')
