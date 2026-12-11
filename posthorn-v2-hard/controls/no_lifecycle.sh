#!/bin/bash
# Control (must score strictly between the no-op and the oracle): the golden v2.0.0 change with the lifecycle
# feature switched off. Run solution/solve.sh first, then this script.
#   - the Postmark event endpoint is never mounted (/events/postmark answers 404)
#   - the `suppressions` subcommand is gone (unknown subcommand)
# Config validation for [lifecycle] is left as is.
set -euo pipefail
cd "${REPO:-/workspace/repo}/core"
sed -i 's/if cfg\.Lifecycle != nil {/if false \&\& cfg.Lifecycle != nil {/' cmd/posthorn/main.go
sed -i 's/case "suppressions":/case "suppressions-disabled":/' cmd/posthorn/main.go
grep -c 'false && cfg.Lifecycle' cmd/posthorn/main.go | grep -q '^1$'
grep -q 'suppressions-disabled' cmd/posthorn/main.go
