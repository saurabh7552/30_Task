#!/bin/bash
# Control (must score 0): everything, but a `json` tag glued to the JSON ("```json{...}```") is also stripped
# (contradicts the checkout's own test and the stated "stays as it is today").
set -euo pipefail
source "$(dirname "$0")/_lib.sh"
apply_all
cd "$REPO"
edit langchain/output_parsers/json.py 're.sub(r"^json(?=\s)", "", body, flags=re.IGNORECASE)' 're.sub(r"^json", "", body, flags=re.IGNORECASE)'
