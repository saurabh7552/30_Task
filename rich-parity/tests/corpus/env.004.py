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
    c = Console(file=Buf(), _environ={'COLUMNS': '24', 'LINES': '40', 'TERM': 'linux-16color', 'COLORTERM': 'yes'}, legacy_windows=False, width=80, height=12, color_system='auto', force_terminal=False)
    emit('size', tuple(c.size))
    emit('width', (c.width, c.height))
    emit('colour', (c.color_system, c.is_terminal, c.is_dumb_terminal, c.no_color))
    emit('options', (c.options.max_width, c.options.size, c.options.legacy_windows, c.options.ascii_only))
    c.print(Rule('title'))
    c.print('A sentence long enough to wrap around at least once or twice when the console is narrow. ' * 2, style='red on #101010')
    c.print(Panel('panel', style='bold blue'))
    tb = Table('a', 'b'); tb.add_row('1', '2'); c.print(tb)
    emit('out', c.file.getvalue())
run('main', scn)
