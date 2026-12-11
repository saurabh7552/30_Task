#!/bin/bash
# Reference solution: the upstream non-test changes between the two releases.
set -e
cd /workspace/repo
git apply --whitespace=nowarn /solution/patch.diff
