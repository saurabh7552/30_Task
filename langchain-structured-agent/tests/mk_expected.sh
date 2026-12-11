#!/bin/bash
# Regenerates tests/cases.json (gen_corpus.py) and tests/expected.json (runner.py on the reference solution).
#   bash tests/mk_expected.sh <checkout of environment/repo with solution/solve.sh applied>
# Needs the task image's python (or an equivalent venv) with the pinned requirements.
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
SOLVED=$(cd "$1" && pwd)
python3 "$HERE/gen_corpus.py" "$HERE/cases.json"
(cd "$SOLVED" && PYTHONDONTWRITEBYTECODE=1 PYTHONPATH="$SOLVED" python3 "$HERE/runner.py" "$HERE/cases.json" "$HERE/expected.json")
# repo_tests/ is a plain copy of environment/repo/tests (the checkout's own tests, restored at verification);
# upstream/test_structured_chat.py is tests/unit_tests/agents/test_structured_chat.py of upstream commit df03267ed.
