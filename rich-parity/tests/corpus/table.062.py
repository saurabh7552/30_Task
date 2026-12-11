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
c = mk(width=30, color='truecolor', record=True)
def scn():
    tb = Table(box=box.SIMPLE, row_styles=['bold', 'none'])
    tb.add_column('col0\nsecond', vertical='middle', justify='center')
    tb.add_column('col1\nsecond\nthird', vertical='top', style='red')
    tb.add_column('col2\nsecond', vertical='top', header_style='italic', min_width=10)
    tb.add_row("", "long text that has to wrap inside a narrow column", "[b]markup[/b]\n[i]x[/i]")
    tb.add_row("日本語\nテスト", "two\nlines", "a\nb\nc\nd\ne")
    c.print(tb)
run('main', scn)
flush(c, 'main')
exported(c, 'rec')
