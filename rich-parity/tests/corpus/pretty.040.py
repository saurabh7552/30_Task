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
c = mk(width=30, color=None)
obj = {'k0': ['text'], 'k1': {'k0': (defaultdict(list, {'d0': deque([[], []]), 'd1': (1+2j, 'a longer string value that is not so short', {},)}),), 'k1': {'k0': [1+2j, Counter({'c0': 1, 'c1': 2, 'c2': 3}), '日本'], 'k1': {'k0': Counter({'c0': 1, 'c1': 2, 'c2': 3, 'c3': 4}), 'k1': {0, 1, 2, 3}, 'k2': OrderedDict([('o0', None), ('o1', 2.5), ('o2', Plain())]), 'k3': DC(a='日本', b='日本', c=[])}, 'k2': RR({0, 1}, key=[{}, 2.5])}, 'k2': defaultdict(list, {'d0': OrderedDict([('o0', {0, 1, 2, 3}), ('o1', {'k0': {}, 'k1': 2.5, 'k2': '日本'}), ('o2', 'text'), ('o3', {'k0': {}, 'k1': {}})]), 'd1': {'k0': Auto(set(), b=()), 'k1': OrderedDict([('o0', []), ('o1', '日本'), ('o2', []), ('o3', Plain())])}, 'd2': OrderedDict([('o0', RR(1+2j, key='日本')), ('o1', Ang('text', name='text')), ('o2', {'k0': {}})])}), 'k3': deque([OrderedDict([('o0', set()), ('o1', {'k0': range(5), 'k1': []}), ('o2', Counter({'c0': 1, 'c1': 2, 'c2': 3}))])])}}
def scn():
    c.print(Pretty(obj, max_depth=0))
run('main', scn)
flush(c, 'main')
