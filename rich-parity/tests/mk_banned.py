"""Authoring tool: which banned imports/calls the checkout's own files already contain (verify.py allows those).
python3 tests/mk_banned.py <repo dir> > tests/base_banned.json   (run with verify.py importable names duplicated below)"""
import ast, json, os, sys
BANNED_IMPORTS = {"marshal", "zlib", "base64", "lzma", "bz2", "binascii", "pickle", "shelve", "zipimport", "importlib", "imp", "subprocess", "ctypes", "runpy", "pkgutil"}
BANNED_CALLS = {"exec", "eval", "compile", "__import__"}
exec(open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "verify.py")).read().split("def banned_found(tree):")[1].split("BANNED_IMPORTS =")[0].join(["def banned_found(tree):", ""]))
root = sys.argv[1]
out = {}
for dp, dn, fn in os.walk(root):
    for f in fn:
        if f.endswith(".py"):
            p = os.path.join(dp, f)
            r = banned_found(ast.parse(open(p, encoding="utf-8").read()))
            if r:
                out[os.path.relpath(p, root)] = sorted(r)
print(json.dumps(out, indent=1, sort_keys=True))
