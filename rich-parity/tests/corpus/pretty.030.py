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
c = mk(width=20, color='standard', encoding='ascii')
obj = NT(RR((OrderedDict([('o0', {0, 1, 2, 3}), ('o1', 'text'), ('o2', 'a longer string value that is not so short'), ('o3', AT(x=AT(x=[], y=2.5), y=deque([{}, set()])))]), '日本', OrderedDict([('o0', set()), ('o1', {'k0': {'k0': 1+2j, 'k1': 1+2j, 'k2': range(5)}}), ('o2', Ang({0}, name={0})), ('o3', ((), deque([b'bytes', {}, Plain()]), OrderedDict([('o0', {}), ('o1', []), ('o2', 1+2j)]),))]),), key=[]), RR((OrderedDict([('o0', {0, 1, 2, 3}), ('o1', 'text'), ('o2', 'a longer string value that is not so short'), ('o3', AT(x=AT(x=[], y=2.5), y=deque([{}, set()])))]), '日本', OrderedDict([('o0', set()), ('o1', {'k0': {'k0': 1+2j, 'k1': 1+2j, 'k2': range(5)}}), ('o2', Ang({0}, name={0})), ('o3', ((), deque([b'bytes', {}, Plain()]), OrderedDict([('o0', {}), ('o1', []), ('o2', 1+2j)]),))]),), key=[]))
def scn():
    emit('pretty_repr', pretty_repr(obj, max_depth=2, max_width=40))
run('main', scn)
flush(c, 'main')
