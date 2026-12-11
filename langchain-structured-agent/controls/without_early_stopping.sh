#!/bin/bash
# Control (must score 0): everything except early_stopping_method="generate" for agents with a message-list scratchpad
# (and the unified scratchpad of the structured/chat agents): the checkout's Agent.return_stopped_response is kept.
set -euo pipefail
source "$(dirname "$0")/_lib.sh"
apply_all
cd "$REPO"
git checkout HEAD -- langchain/agents/agent.py
