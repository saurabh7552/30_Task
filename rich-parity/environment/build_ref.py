"""Build the shipped reference: copy the package, drop docstrings, compile to legacy-layout .pyc, delete sources.

usage: build_ref.py SRC_PACKAGE_DIR OUT_PACKAGE_DIR
Run with the same interpreter that will import the result (the .pyc magic number must match).
"""
import ast
import os
import py_compile
import shutil
import sys

src, out = sys.argv[1], sys.argv[2]
shutil.copytree(src, out, ignore=shutil.ignore_patterns("__pycache__", "*.pyc"))


def strip(tree: ast.AST) -> None:
    for node in ast.walk(tree):
        if isinstance(node, (ast.Module, ast.ClassDef, ast.FunctionDef, ast.AsyncFunctionDef)):
            body = node.body
            if (
                body
                and isinstance(body[0], ast.Expr)
                and isinstance(body[0].value, ast.Constant)
                and isinstance(body[0].value.value, str)
            ):
                del body[0]
                if not body:
                    body.append(ast.Pass())


count = 0
for root, _dirs, files in os.walk(out):
    for name in files:
        if not name.endswith(".py"):
            continue
        path = os.path.join(root, name)
        with open(path, encoding="utf-8") as f:
            tree = ast.parse(f.read(), path)
        strip(tree)
        ast.fix_missing_locations(tree)
        code = ast.unparse(tree) + "\n"
        with open(path, "w", encoding="utf-8") as f:
            f.write(code)
        py_compile.compile(path, cfile=path + "c", doraise=True, optimize=0, dfile="rich/" + name)
        os.remove(path)
        count += 1
print("compiled", count, "modules")
