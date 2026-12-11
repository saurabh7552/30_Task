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
PKG = os.path.basename(out.rstrip("/"))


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
        path = os.path.join(root, name)
        if not name.endswith(".py"):
            continue
        with open(path, encoding="utf-8") as f:
            source = f.read()
        rel = os.path.relpath(path, out)
        # docstrings are stripped in the areas the deployed build changed; elsewhere (and wherever the code
        # itself reads __doc__) the module is compiled as it is
        if rel.split(os.sep)[0] in ("agents", "output_parsers") and "__doc__" not in source:
            tree = ast.parse(source, path)
            strip(tree)
            ast.fix_missing_locations(tree)
            with open(path, "w", encoding="utf-8") as f:
                f.write(ast.unparse(tree) + "\n")
        py_compile.compile(path, cfile=path + "c", doraise=True, optimize=0,
                           dfile=PKG + "/" + os.path.relpath(path, out))
        os.remove(path)
        count += 1
print("compiled", count, "modules")
