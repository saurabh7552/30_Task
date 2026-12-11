#!/usr/bin/env bash
# Oracle: apply the reference implementation
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
cd "${REPO:-/workspace/strata}"
git apply --whitespace=nowarn "$HERE/fix.patch"
