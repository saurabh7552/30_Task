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
obj = {'k0': (OrderedDict([('o0', {0, 1, 2, 3}), ('o1', (True, {}, 2.5,))]),), 'k1': 1, 'k2': {'k0': {'k0': RR('日本', key=Plain()), 'k1': {0}, 'k2': Auto({}, b={}), 'k3': Counter({'c0': 1, 'c1': 2, 'c2': 3, 'c3': 4})}, 'k1': RR(Counter({'c0': 1, 'c1': 2, 'c2': 3}), key=Counter({'c0': 1, 'c1': 2, 'c2': 3})), 'k2': defaultdict(list, {'d0': NT((), ())}), 'k3': {0, 1, 2}}}
def scn():
    c.print(Panel(Pretty(obj, max_depth=2, expand_all=True), title='p'))
    tb = Table('a', 'b'); tb.add_row(Pretty(obj, max_depth=2, expand_all=True), 'x'); c.print(tb)
run('main', scn)
flush(c, 'main')
