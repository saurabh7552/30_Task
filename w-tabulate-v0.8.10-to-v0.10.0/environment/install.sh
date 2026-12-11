#!/bin/bash
# Build-time install (network available). The workspace is offline once the task starts.
set -x
cd /workspace/repo
export SETUPTOOLS_SCM_PRETEND_VERSION=0.8.10 PDM_BUILD_SCM_VERSION=0.8.10 HATCH_BUILD_HOOK_VCS_VERSION=0.8.10
# Each requirement separately: one that does not resolve on this Python must not block the rest.
while read -r req; do [ -n "$req" ] && python -m pip install --no-cache-dir -q "$req" || echo "skipped: $req"; done < /tmp/requirements-extra.txt
python -m pip install --no-cache-dir -q --no-build-isolation -e . || python -m pip install --no-cache-dir -q -e . || echo "editable install failed; PYTHONPATH is used"
python -m pip install --no-cache-dir -q pytest pytest-cov
