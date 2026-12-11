#!/usr/bin/env python3
"""Control (must score strictly between the no-op and the oracle): the 4.52.0 source with the import-path policy
disabled, i.e. the allow/deny lists never deny anything. Run solution/solve.sh first, then this script."""
import os, re
repo = os.environ.get("REPO", "/workspace/repo")
p = os.path.join(repo, "jsonargparse", "_common.py")
s = open(p, encoding="utf-8").read()
new, n = re.subn(r"(def denying_import_path_entry\([^)]*\)[^:]*:\n)", r"\1    return None\n", s, count=1)
assert n == 1, "denying_import_path_entry not found"
open(p, "w", encoding="utf-8").write(new)
print("import path policy disabled")
