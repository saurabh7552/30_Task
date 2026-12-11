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
c = mk(width=100, color='truecolor')
obj = AT(x=defaultdict(list, {'d0': {'k0': Counter({'c0': 1}), 'k1': {0, 1}, 'k2': RR(defaultdict(list, {'d0': b'bytes', 'd1': {}}), key=defaultdict(list, {'d0': 2.5, 'd1': 1, 'd2': 'a longer string value that is not so short'})), 'k3': [Ang({}, name='日本')]}}), y=OrderedDict([('o0', Ang(RR(NT(2.5, True), key=Ang({}, name='text')), name=({'k0': set(), 'k1': b'bytes', 'k2': None}, {'k0': set(), 'k1': (), 'k2': True, 'k3': '日本'}, NT(Plain(), Plain()), {'k0': 1, 'k1': True, 'k2': range(5), 'k3': 2.5},)))]))
def scn():
    c.print(Pretty(obj, max_length=3, indent_guides=True))
run('main', scn)
flush(c, 'main')
