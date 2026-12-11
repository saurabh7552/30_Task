#!/bin/bash
# Control (must score 0): structured chat agent fully fixed (prompt, repair request) plus all parsers, but the
# four sibling agents (chat, conversational chat, zero-shot, conversational) keep inserting tool text unescaped.
set -euo pipefail
source "$(dirname "$0")/_lib.sh"
apply_all
cd "$REPO"
python3 - <<'PY'
import re
for p in ["langchain/agents/chat/base.py", "langchain/agents/conversational_chat/base.py",
          "langchain/agents/mrkl/base.py", "langchain/agents/conversational/base.py"]:
    s = open(p, encoding="utf-8").read()
    s = s.replace("escape_braces(tool.name)", "tool.name").replace("escape_braces(tool.description)", "tool.description")
    open(p, "w", encoding="utf-8").write(s)
PY
