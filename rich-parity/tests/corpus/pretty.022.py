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
c = mk(width=40, color='truecolor')
obj = AT(x=AT(x=[{'k0': DC(a=deque(['a longer string value that is not so short']), b=b'bytes', c=[]), 'k1': 'a longer string value that is not so short', 'k2': RR(Counter({'c0': 1, 'c1': 2}), key=None)}, {'k0': {'k0': {'k0': b'bytes'}, 'k1': NT(Plain(), range(5)), 'k2': {'k0': Plain(), 'k1': b'bytes', 'k2': (), 'k3': b'bytes'}}, 'k1': [NT([], {}), DC(a=1, b=[], c=[2.5]), deque([1, b'bytes', '日本', '日本']), Auto((), b=Plain())]}, ({'k0': (None, '日本', [],), 'k1': [{}, 2.5, Plain()], 'k2': AT(x=range(5), y=())}, [defaultdict(list, {'d0': 'a longer string value that is not so short', 'd1': (), 'd2': 'text', 'd3': b'bytes'}), deque([[], '日本', b'bytes', Plain()]), {'k0': 2.5, 'k1': ()}], {'k0': DC(a=(), b=[], c=[True]), 'k1': Counter({'c0': 1, 'c1': 2, 'c2': 3}), 'k2': {0, 1, 2}},)], y=[{'k0': DC(a=deque(['a longer string value that is not so short']), b=b'bytes', c=[]), 'k1': 'a longer string value that is not so short', 'k2': RR(Counter({'c0': 1, 'c1': 2}), key=None)}, {'k0': {'k0': {'k0': b'bytes'}, 'k1': NT(Plain(), range(5)), 'k2': {'k0': Plain(), 'k1': b'bytes', 'k2': (), 'k3': b'bytes'}}, 'k1': [NT([], {}), DC(a=1, b=[], c=[2.5]), deque([1, b'bytes', '日本', '日本']), Auto((), b=Plain())]}, ({'k0': (None, '日本', [],), 'k1': [{}, 2.5, Plain()], 'k2': AT(x=range(5), y=())}, [defaultdict(list, {'d0': 'a longer string value that is not so short', 'd1': (), 'd2': 'text', 'd3': b'bytes'}), deque([[], '日本', b'bytes', Plain()]), {'k0': 2.5, 'k1': ()}], {'k0': DC(a=(), b=[], c=[True]), 'k1': Counter({'c0': 1, 'c1': 2, 'c2': 3}), 'k2': {0, 1, 2}},)]), y=RR({0}, key=set()))
def scn():
    emit('pretty_repr', pretty_repr(obj, max_depth=4, max_width=40))
run('main', scn)
flush(c, 'main')
