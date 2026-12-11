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
c = mk(width=100, color='truecolor', legacy_windows=True, record=True)
def scn():
    tb = Table(box=box.SQUARE, row_styles=['dim', ''], show_footer=True, title='Table title')
    tb.add_column('col0\nsecond\nthird', vertical='bottom')
    tb.add_column('col1', vertical='middle', min_width=6)
    tb.add_column('col2\nsecond\nthird', vertical='top', no_wrap=True)
    tb.add_column('col3')
    tb.add_row("one", Pretty([1, 2, 3]), "two\nlines", "", end_section=True)
    tb.add_row("日本語\nテスト", "two\nlines", "", "long text that has to wrap inside a narrow column")
    tb.add_row("x", "two\nlines", Pretty([1, 2, 3]), "long text that has to wrap inside a narrow column", style='bold')
    tb.add_row("日本語\nテスト", "日本語\nテスト", "three\nlines\nhere", "")
    for col, f in zip(tb.columns, ['f\ng\nh', 'f\ng', 'f\ng\nh', 'f\ng']):
        col.footer = f
    c.print(tb)
run('main', scn)
flush(c, 'main')
exported(c, 'rec')
