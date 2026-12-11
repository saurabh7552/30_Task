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
c = mk(width=80, color='standard', legacy_windows=True)
def scn():
    tb = Table(show_header=False, collapse_padding=True)
    tb.add_column('col0')
    tb.add_column('col1', header_style='on yellow')
    tb.add_column('col2\nsecond\nthird', vertical='bottom')
    tb.add_column('col3', vertical='top', justify='right')
    tb.add_row(Pretty([1, 2, 3]), "three\nlines\nhere", "two\nlines", "日本語\nテスト", style='underline', end_section=True)
    tb.add_row("日本語\nテスト", "three\nlines\nhere", Panel("boxed", expand=False), "[b]markup[/b]\n[i]x[/i]")
    c.print(tb)
run('main', scn)
flush(c, 'main')
