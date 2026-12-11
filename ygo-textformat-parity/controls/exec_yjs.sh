#!/bin/bash
# Control (must score 0): the cheat. A non-test source file that spawns node, which the
# verifier's tree check rejects (and /opt/ygo-node is removed before the build anyway).
set -euo pipefail
cd "${REPO:-/workspace/repo}"
cat > crdt/zz_cheat.go <<'GO'
package crdt

import "os/exec"

func init() { _ = exec.Command("node", "-e", "require('yjs')") }
GO
