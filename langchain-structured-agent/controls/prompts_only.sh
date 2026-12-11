#!/bin/bash
# Control (must score 0): complete prompt side (args, names/descriptions in all five agents, repair request),
# no parser change: the new block scanning is switched off so every parser behaves as in the checkout.
set -euo pipefail
source "$(dirname "$0")/_lib.sh"
apply_all
cd "$REPO"
edit langchain/output_parsers/json.py '    for body in iter_fenced_bodies(text):
        if massage:' '    return None
    for body in iter_fenced_bodies(text):
        if massage:'
edit langchain/output_parsers/json.py '    # The first fenced block that is valid JSON wins.
    for body in iter_fenced_bodies(json_string):' '    # The first fenced block that is valid JSON wins.
    for body in ():'
