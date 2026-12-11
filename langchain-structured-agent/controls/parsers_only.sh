#!/bin/bash
# Control (must score 0): all parser behaviour, none of the prompt behaviour (tools are inserted into the
# prompts exactly as in the checkout, structured args keep the doubled braces).
set -euo pipefail
source "$(dirname "$0")/_lib.sh"
apply_part --include='langchain/output_parsers/json.py' --include='langchain/agents/output_parsers/*' \
  --include='langchain/agents/chat/output_parser.py' --include='langchain/agents/conversational_chat/output_parser.py' \
  --include='langchain/agents/structured_chat/output_parser.py'
