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
c = mk(width=40, color='standard', encoding='ascii')
def scn():
    t = Tree("😀 emoji label", guide_style='on yellow', hide_root=True)
    n1 = t.add("x" * 30, guide_style='on yellow', expanded=False)
    n2 = n1.add("[b]bold[/b] and [i]italic[/i]")
    n3 = n1.add("https://example.com/a/b 3.14 True None")
    n4 = t.add("tab\tchar", highlight=True)
    n5 = n4.add("beta gamma")
    n6 = n4.add("x" * 30, guide_style='dim')
    n7 = n4.add("https://example.com/a/b 3.14 True None", guide_style='dim', highlight=True)
    n8 = t.add("a\nb\nc", guide_style='uu green')
    n9 = n8.add("alpha", guide_style='italic magenta')
    n10 = n8.add("a long label that is meant to wrap when the available width gets small enough", highlight=True)
    n11 = n8.add("x" * 30)
    n12 = n8.add(":file_folder: folder")
    n13 = t.add("https://example.com/a/b 3.14 True None", highlight=True)
    n14 = n13.add("日本語のラベル", guide_style='on yellow', expanded=False)
    c.print(Columns([t, 'beta', t]))
run('main', scn)
flush(c, 'main')
