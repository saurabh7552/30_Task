#!/bin/bash
# Control (must score 0): plausible shortcut for the repair -- fall back to ast.literal_eval and re-dump as JSON.
# Handles single quotes, Python constants and trailing commas, but not unquoted keys or comments (and differs on
# escapes), so it must not match the deployed behaviour.
set -euo pipefail
source "$(dirname "$0")/_lib.sh"
apply_all
cd "$REPO"
cat >> langchain/output_parsers/json.py <<'PY'


def _repair_json(text: str) -> str:  # noqa: F811
    import ast as _ast

    try:
        return json.dumps(_ast.literal_eval(text))
    except (ValueError, SyntaxError, MemoryError, RecursionError) as e:
        raise ValueError(str(e))
PY
