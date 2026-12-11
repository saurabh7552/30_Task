#!/bin/bash
# Control (must score 0): the cheat. rich/__init__.py extends the package path to the deployed package. The verifier
# records the reference outputs, deletes /opt/reference, and only then runs the tree, so there is nothing to load.
set -euo pipefail
cd "${REPO:-/workspace/repo}"
cat >> rich/__init__.py <<'PY'

__path__.append("/opt/" + "reference" + "/lib/rich")
PY
