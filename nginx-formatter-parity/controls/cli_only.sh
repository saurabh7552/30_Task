#!/bin/bash
# Control (must score 0): the CLI and file handling at the target revision, the formatting engine
# (internal/nginx, internal/formatter) left at v2.3.0.
set -euo pipefail
cd "${REPO:-/workspace/repo}"
sed -n '/^git apply/,$p' "${SOLUTION:-/solution/solve.sh}" | sed '1d;$d' > /tmp/upstream.patch
git apply --whitespace=nowarn --exclude='internal/nginx/*' --exclude='internal/formatter/*' /tmp/upstream.patch
