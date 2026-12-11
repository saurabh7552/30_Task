#!/bin/bash
# Control (must score 0): plausible shortcut for the block scan -- fences are paired 1-2, 3-4, ... in reading
# order, so a "```" inside a JSON string, or an inline "```x```" in prose before the action, shifts every pair.
set -euo pipefail
source "$(dirname "$0")/_lib.sh"
apply_all
cd "$REPO"
edit langchain/output_parsers/json.py '    for i, start in enumerate(marks):
        for end in marks[i + 1 :]:' '    for i, start in enumerate(marks):
        if i % 2:
            continue
        for end in marks[i + 1 : i + 2]:'
