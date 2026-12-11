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
def scn():
    from rich.style import Style
    line = [Segment('日テ한\u200b→ｱ҃-本́', Style(bold=True)), Segment('́本 aЀ語')]
    emit('len', Segment.get_line_length(line))
    for w in (0, 1, 3, 6, 12):
        emit('adjust %d' % w, [(x.text, str(x.style)) for x in Segment.adjust_line_length(line, w)])
run('main', scn)
