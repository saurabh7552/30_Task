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
c = mk(width=30, color='256')
obj = Ang(Ang({'k0': {0}, 'k1': Ang(Ang('a longer string value that is not so short', name='日本'), name=OrderedDict([('o0', ()), ('o1', 'a longer string value that is not so short'), ('o2', ())]))}, name=OrderedDict([('o0', (Ang(range(5), name=range(5)), RR(Plain(), key=range(5)), [2.5, 1+2j], Ang({}, name={}),))])), name=Ang({'k0': {0}, 'k1': Ang(Ang('a longer string value that is not so short', name='日本'), name=OrderedDict([('o0', ()), ('o1', 'a longer string value that is not so short'), ('o2', ())]))}, name=OrderedDict([('o0', (Ang(range(5), name=range(5)), RR(Plain(), key=range(5)), [2.5, 1+2j], Ang({}, name={}),))])))
def scn():
    emit('pretty_repr', pretty_repr(obj, max_depth=0, max_width=60))
run('main', scn)
flush(c, 'main')
