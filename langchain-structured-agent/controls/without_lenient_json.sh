#!/bin/bash
# Control (must score 0): everything except the repair of almost-JSON blocks (comments, trailing commas, single quotes,
# unquoted keys, Python constants): blocks must be strict JSON.
set -euo pipefail
source "$(dirname "$0")/_lib.sh"
apply_all
cd "$REPO"
cat >> langchain/output_parsers/json.py <<'PY'


def _repair_json(text: str) -> str:  # noqa: F811
    return text
PY
