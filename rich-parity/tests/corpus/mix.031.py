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
c = mk(width=40, color='truecolor', encoding='ascii', record=True)
def scn():
    obj = {'k0': 1, 'k1': [NT(DC(a=range(5), b=b'bytes', c=[None]), DC(a=range(5), b=b'bytes', c=[None])), Auto(Ang('日本', name=b'bytes'), b=RR(1, key=None)), set()], 'k2': [RR(Auto(Plain(), b=Plain()), key=1), {'k0': 'a longer string value that is not so short', 'k1': None, 'k2': DC(a='text', b='日本', c=[{}, 1+2j])}, [[1], Ang(1, name=Plain()), {'k0': 1+2j, 'k1': (), 'k2': 1+2j, 'k3': 1}, AT(x=b'bytes', y=2.5)]]}
    t = Tree('objects', hide_root=False, guide_style='dim')
    t.add(Pretty(obj, max_depth=2))
    t.add(Pretty(obj, max_depth=3, expand_all=True))
    c.print(t)
run('main', scn)
flush(c, 'main')
exported(c, 'rec')
