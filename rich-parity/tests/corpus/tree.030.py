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
c = mk(width=30, color='truecolor', record=True)
def scn():
    t = Tree("root", hide_root=True)
    n1 = t.add("[b]bold[/b] and [i]italic[/i]", style='dim')
    n2 = n1.add("é́ combining", style='dim')
    n3 = n2.add(Pretty({"a": [1, 2]}), guide_style='dim')
    n4 = n1.add("日本語のラベル")
    n5 = n4.add("[b]bold[/b] and [i]italic[/i]", expanded=False)
    n6 = n4.add("日本語のラベル", style='underline', guide_style='bold')
    n7 = n4.add("tab\tchar", expanded=False)
    n8 = n4.add("a long label that is meant to wrap when the available width gets small enough", style='bold')
    n9 = t.add("https://example.com/a/b 3.14 True None", guide_style='bold on white')
    n10 = n9.add("[b]bold[/b] and [i]italic[/i]", guide_style='bold')
    n11 = n10.add("a\nb\nc", style='bold yellow on blue')
    n12 = n10.add("[b]bold[/b] and [i]italic[/i]")
    n13 = n9.add("日本語のラベル")
    n14 = n9.add("é́ combining", style='bold')
    n15 = n9.add("two\nlines", style='green')
    n16 = n15.add("😀 emoji label", guide_style='bold red')
    n17 = n15.add("https://example.com/a/b 3.14 True None", style='on red', highlight=True)
    n18 = n15.add("tab\tchar", style='bold yellow on blue')
    n19 = n15.add("root", guide_style='bold on white')
    c.print(Columns([t, 'beta', t]))
run('main', scn)
flush(c, 'main')
exported(c, 'rec')
