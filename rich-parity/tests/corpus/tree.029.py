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
    t = Tree("tab\tchar", guide_style='dim')
    n1 = t.add("日本語のラベル", style='italic cyan', guide_style='bold red')
    n2 = n1.add("é́ combining", guide_style='bold on white')
    n3 = n2.add("a long label that is meant to wrap when the available width gets small enough", guide_style='bold red')
    n4 = n2.add("root")
    t.hide_root = True
    c.print(t)
    m = Measurement.get(c, c.options, t)
    emit('measure', tuple(m))
run('main', scn)
flush(c, 'main')
