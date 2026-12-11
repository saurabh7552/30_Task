#!/bin/bash
# Harbor verifier entry point: restores the hidden target-version tests over the
# agent's repository and requires every expected test to pass.
set -u
exec python3 /tests/grade.py
