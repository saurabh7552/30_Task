#!/bin/bash
# Control (must score 0): plausible prompt "fix" -- the whole assembled template is escaped before it is turned
# into a prompt (so user prefixes / suffixes / format instructions stop being templates) in the chat family.
set -euo pipefail
source "$(dirname "$0")/_lib.sh"
apply_all
cd "$REPO"
python3 - <<'PY'
p = "langchain/agents/structured_chat/base.py"
s = open(p, encoding="utf-8").read()
s = s.replace('template = "\\n\\n".join([prefix, formatted_tools, format_instructions, suffix])',
              'template = "\\n\\n".join([escape_braces(prefix), formatted_tools, format_instructions, escape_braces(suffix)])')
open(p, "w", encoding="utf-8").write(s)
PY
grep -q "escape_braces(prefix)" langchain/agents/structured_chat/base.py
