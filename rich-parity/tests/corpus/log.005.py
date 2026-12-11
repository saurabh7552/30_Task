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
c = mk(width=90, color='truecolor')
import logging
from rich.logging import RichHandler
def scn():
    log = logging.getLogger('parity.log.005')
    log.handlers[:] = []
    log.propagate = False
    log.setLevel(logging.DEBUG)
    log.addHandler(RichHandler(console=c, show_time=False, show_path=False, highlighter=UpperHL()))
    log.debug('second 99 line', extra={'highlighter': NULLHL, 'markup': True})
    log.debug('second 99 line', extra={})
    log.error('second 99 line', extra={'markup': False})
run('main', scn)
flush(c, 'main')
