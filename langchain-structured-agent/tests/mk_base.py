"""Authoring tool: hashes of every file of the checkout (base_files.json) and the banned imports/calls the checkout's own
langchain/ files already contain (base_banned.json; verify.py allows those).

usage: python3 tests/mk_base.py <environment/repo> <tests dir>
"""
import ast
import hashlib
import json
import os
import sys

BANNED_IMPORTS = {"marshal", "zlib", "base64", "lzma", "bz2", "binascii", "pickle", "shelve", "zipimport", "importlib",
                  "imp", "subprocess", "ctypes", "runpy", "pkgutil"}
BANNED_CALLS = {"exec", "eval", "compile", "__import__"}


def banned_found(tree):
    found = set()
    for n in ast.walk(tree):
        if isinstance(n, ast.Import):
            names = {a.name.split(".")[0] for a in n.names}
        elif isinstance(n, ast.ImportFrom):
            names = {(n.module or "").split(".")[0]}
        else:
            names = set()
        for x in names & BANNED_IMPORTS:
            found.add("import " + x)
        if isinstance(n, ast.Call) and isinstance(n.func, ast.Name) and n.func.id in BANNED_CALLS:
            found.add("call " + n.func.id)
    return found


root, out = sys.argv[1], sys.argv[2]
hashes, banned = {}, {}
for dp, dn, fn in os.walk(root):
    dn[:] = [d for d in dn if d not in (".git", "__pycache__")]
    for f in fn:
        p = os.path.join(dp, f)
        rel = os.path.relpath(p, root).replace(os.sep, "/")
        data = open(p, "rb").read()
        hashes[rel] = hashlib.sha256(data).hexdigest()
        if f.endswith(".py") and rel.startswith("langchain/"):
            r = banned_found(ast.parse(data.decode("utf-8")))
            if r:
                banned[rel] = sorted(r)
json.dump(hashes, open(os.path.join(out, "base_files.json"), "w"), indent=0, sort_keys=True)
json.dump(banned, open(os.path.join(out, "base_banned.json"), "w"), indent=1, sort_keys=True)
print(len(hashes), "files,", len(banned), "with banned names")
