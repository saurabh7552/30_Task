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
c = mk(width=16, color=None)
def scn():
    t = Tree("日本語のラベル", guide_style='bold red', hide_root=True)
    n1 = t.add("x" * 30, style='bold yellow on blue', expanded=False)
    n2 = n1.add("https://example.com/a/b 3.14 True None", guide_style='on yellow')
    n3 = n2.add(JSON('{"k": [1, 2]}'), style='bold', guide_style='underline', highlight=True)
    n4 = n3.add("tab\tchar", guide_style='dim')
    n5 = n3.add(Panel("boxed", expand=False), highlight=True)
    n6 = n3.add("two\nlines")
    n7 = n3.add("a\nb\nc")
    n8 = n2.add(Text("styled", style="magenta"), style='on red')
    n9 = n8.add("alpha")
    n10 = n8.add("日本語のラベル", style='bold')
    n11 = n8.add("日本語のラベル")
    c.print(Group('before', t, 'after'))
run('main', scn)
flush(c, 'main')
