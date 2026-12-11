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
c = mk(width=100, color='standard', encoding='ascii', record=True)
obj = [deque([DC(a=deque([OrderedDict([('o0', b'bytes'), ('o1', '日本'), ('o2', '日本'), ('o3', 'text')]), {'k0': b'bytes', 'k1': 'text', 'k2': True}, [Plain(), 2.5, 1, []]]), b=Counter({'c0': 1, 'c1': 2}), c=[Counter({'c0': 1, 'c1': 2, 'c2': 3})]), {0, 1, 2}]), NT(None, {'k0': b'bytes'}), OrderedDict([('o0', {'k0': 2.5, 'k1': Ang(AT(x=[], y=1), name=AT(x=[], y=1)), 'k2': [Plain(), AT(x=Plain(), y=Plain())]}), ('o1', defaultdict(list, {'d0': ([{}, Plain(), 2.5], {'k0': True, 'k1': (), 'k2': 'text', 'k3': ()}, {'k0': [], 'k1': b'bytes', 'k2': 1+2j},), 'd1': [deque([range(5), []]), 'a longer string value that is not so short']}))])]
def scn():
    c.print(Pretty(obj, max_depth=4, indent_guides=True))
run('main', scn)
flush(c, 'main')
exported(c, 'rec')
