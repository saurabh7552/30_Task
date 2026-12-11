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
obj = OrderedDict([('o0', NT({0, 1, 2}, deque([DC(a=range(5), b=range(5), c=[]), Ang('text', name=Plain())]))), ('o1', {0, 1, 2, 3}), ('o2', [[Ang('a longer string value that is not so short', name=True), Ang(1+2j, name='日本')], 'a longer string value that is not so short'])])
def scn():
    c.print(Pretty(obj, max_depth=4, max_string=3, indent_guides=True))
run('main', scn)
flush(c, 'main')
