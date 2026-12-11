#!/bin/bash
# Control (must score 0): everything, but when several blocks qualify the last one is used instead of the first.
set -euo pipefail
source "$(dirname "$0")/_lib.sh"
apply_all
cd "$REPO"
cat >> langchain/output_parsers/json.py <<'PY'


_first_pass_iter = iter_fenced_bodies


def iter_fenced_bodies(text: str):  # noqa: F811
    return iter(list(_first_pass_iter(text))[::-1])
PY
