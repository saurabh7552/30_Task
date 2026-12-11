#!/bin/bash
# Control (must score 0): everything except the repair request of the structured chat agent, which still
# carries the raw format instructions (the default parser is built without the rendered text).
set -euo pipefail
source "$(dirname "$0")/_lib.sh"
apply_all
cd "$REPO"
python3 - <<'PY'
p = "langchain/agents/structured_chat/base.py"
s = open(p, encoding="utf-8").read()
i = s.index("        if output_parser is not None:\n            _output_parser = output_parser")
j = s.index("        return cls(", i)
s = s[:i] + "        _output_parser = output_parser or cls._get_default_output_parser(llm=llm)\n" + s[j:]
open(p, "w", encoding="utf-8").write(s)
PY
