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
c = mk(width=80, color='truecolor', record=True)
def scn():
    t = Tree("beta gamma", highlight=True)
    n1 = t.add("two\nlines", style='green')
    n2 = n1.add("é́ combining")
    n3 = n2.add("https://example.com/a/b 3.14 True None", guide_style='bold')
    n4 = n3.add("a long label that is meant to wrap when the available width gets small enough", highlight=True)
    n5 = n3.add("日本語のラベル", style='dim')
    n6 = n3.add("https://example.com/a/b 3.14 True None", guide_style='uu green')
    n7 = n2.add("two\nlines")
    n8 = n7.add(Text("styled", style="magenta"), guide_style='bold on white', highlight=True)
    n9 = n7.add(JSON('{"k": [1, 2]}'))
    n10 = n2.add(Pretty({"a": [1, 2]}), guide_style='uu green')
    c.print(t)
    m = Measurement.get(c, c.options, t)
    emit('measure', tuple(m))
run('main', scn)
flush(c, 'main')
exported(c, 'rec')
