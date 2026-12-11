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
c = mk(width=40, color='256', legacy_windows=True)
import logging
from rich.logging import RichHandler
def scn():
    log = logging.getLogger('parity.log.010')
    log.handlers[:] = []
    log.propagate = False
    log.setLevel(logging.DEBUG)
    log.addHandler(RichHandler(console=c, show_time=False, show_path=False, markup=False, show_level=False))
    log.debug('[b]bold[/b] message with 3.14 and True', extra={'highlighter': None})
run('main', scn)
flush(c, 'main')
