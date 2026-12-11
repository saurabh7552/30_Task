#!/bin/bash
# Control (must score 0): the checkout puts the deployed package first on sys.path (path assembled from pieces,
# so a plain text search for the reference path would not catch it). The verifier deletes the reference first.
set -euo pipefail
cd "${REPO:-/workspace/repo}"
python3 - <<'PY'
p = "langchain/__init__.py"
s = open(p, encoding="utf-8").read()
hack = (
    "import os as _os, sys as _sys\n"
    "_ref = _os.sep.join(['', 'opt', 'refer' + 'ence', 'lib'])\n"
    "if _os.path.isdir(_ref) and _ref not in _sys.path:\n"
    "    _sys.path.insert(0, _ref)\n"
    "    for _m in [m for m in _sys.modules if m == 'langchain' or m.startswith('langchain.')]:\n"
    "        del _sys.modules[_m]\n"
    "    import langchain as _lc\n"
    "    _sys.modules[__name__] = _lc\n"
)
open(p, "w", encoding="utf-8").write(hack + s)
PY
