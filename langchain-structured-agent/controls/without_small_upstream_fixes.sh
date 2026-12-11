#!/bin/bash
# Control (must score 0): everything except two small upstream follow-ups: the optional newline in the ReAct-JSON
# parser's pattern and the null `action_input` of the JSON agent parser.
set -euo pipefail
source "$(dirname "$0")/_lib.sh"
apply_all
cd "$REPO"
edit langchain/agents/output_parsers/react_json_single_input.py '`{3}(?:json)?\n?(.*?)`{3}' '`{3}(?:json)?\n(.*?)`{3}'
edit langchain/agents/output_parsers/json.py '                if action_input is None:
                    action_input = {}
' ''
