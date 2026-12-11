#!/bin/bash
# Control (must score 0): everything except the `format_instructions` field of the chat, conversational chat,
# conversational and MRKL output parsers (the instructions stay a module constant).
set -euo pipefail
source "$(dirname "$0")/_lib.sh"
apply_all
cd "$REPO"
python3 - <<'PY'
import re
for p in ["langchain/agents/chat/output_parser.py", "langchain/agents/conversational_chat/output_parser.py",
          "langchain/agents/conversational/output_parser.py", "langchain/agents/mrkl/output_parser.py"]:
    s = open(p, encoding="utf-8").read()
    s = s.replace('    format_instructions: str = FORMAT_INSTRUCTIONS\n    """Default formatting instructions"""\n\n', "")
    s = s.replace("return self.format_instructions", "return FORMAT_INSTRUCTIONS")
    assert "self.format_instructions" not in s
    open(p, "w", encoding="utf-8").write(s)
PY
