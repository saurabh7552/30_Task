#!/usr/bin/env python3
"""skillcheck — Python port of the Skillscript parser + linter.

Usage: python3 skillcheck.py [--options OPTIONS.json] SKILL_FILE

Must print exactly what `skillcheck-ref` prints (stdout bytes) and exit with
the same status. See /workspace/skillcheck-py/README.md.
"""
import sys


def main(argv):
    sys.stderr.write("skillcheck: not implemented yet\n")
    return 3


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
