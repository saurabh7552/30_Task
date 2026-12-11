#!/bin/bash
# Control (must score 0): only the upstream fix #10480 -- StructuredChatAgent escapes the args schema once.
# Names/descriptions, sibling agents, the repair request and all parsers stay as they were.
set -euo pipefail
source "$(dirname "$0")/_lib.sh"
cd "$REPO"
edit langchain/agents/structured_chat/base.py \
  'args_schema = re.sub("}", "}}}}", re.sub("{", "{{{{", str(tool.args)))' \
  'args_schema = re.sub("}", "}}", re.sub("{", "{{", str(tool.args)))'
