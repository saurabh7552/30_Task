#!/bin/bash
# Control (must score 0): the formatting engine (internal/nginx, internal/formatter) at the target
# revision, but the CLI and file handling (internal/cmd, internal/updater, internal/checker) left at
# v2.3.0: no stdin/--check/positional path, return rewriting still on, old directory behaviour.
set -euo pipefail
cd "${REPO:-/workspace/repo}"
sed -n '/^git apply/,$p' "${SOLUTION:-/solution/solve.sh}" | sed '1d;$d' > /tmp/upstream.patch
git apply --whitespace=nowarn --include='internal/nginx/*' --include='internal/formatter/*' /tmp/upstream.patch
