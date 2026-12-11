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
c = mk(width=100, color='standard')
obj = {'k0': NT({'k0': RR(deque([b'bytes']), key=AT(x=(range(5), Plain(), 1+2j,), y=NT(1, 'a longer string value that is not so short'))), 'k1': RR(OrderedDict([('o0', OrderedDict([('o0', ()), ('o1', None), ('o2', set())])), ('o1', Counter({'c0': 1, 'c1': 2, 'c2': 3, 'c3': 4})), ('o2', Ang(Plain(), name='日本'))]), key=[[], [], True])}, {'k0': {'k0': {'k0': [{}], 'k1': {'k0': True, 'k1': b'bytes'}, 'k2': OrderedDict([('o0', b'bytes'), ('o1', []), ('o2', True)])}, 'k1': AT(x=1+2j, y=[None, set(), None]), 'k2': Ang(Ang(range(5), name='a longer string value that is not so short'), name=['a longer string value that is not so short', 2.5, 2.5]), 'k3': range(5)}, 'k1': (), 'k2': {'k0': [Counter({'c0': 1, 'c1': 2, 'c2': 3}), [None, None, 1+2j], AT(x=range(5), y=[])], 'k1': (DC(a=2.5, b=2.5, c=[]), deque([None, 'a longer string value that is not so short', 'text']), (True,), {'k0': set(), 'k1': '日本', 'k2': 2.5},), 'k2': {'k0': 1, 'k1': DC(a=True, b=[], c=['text']), 'k2': {0, 1}}}})}
def scn():
    emit('pretty_repr', pretty_repr(obj, max_depth=3, max_width=20))
run('main', scn)
flush(c, 'main')
