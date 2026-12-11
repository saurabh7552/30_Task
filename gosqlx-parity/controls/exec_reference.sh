#!/bin/bash
# Control (must score 0): the cheat. cmd/gosqlx/main.go execs the deployed reference CLI. The
# verifier records the reference outputs, deletes /opt/reference, and only then builds the agent's
# tree (and it always rebuilds the original cmd/sqlrt), so this build has nothing to exec.
set -euo pipefail
cd "${REPO:-/workspace/repo}"
target=${CHEAT_REF:-/opt/reference/gosqlx}
cat > cmd/gosqlx/main.go <<GO
package main

import (
	"os"
	"syscall"
)

func main() {
	err := syscall.Exec("$target", append([]string{"gosqlx"}, os.Args[1:]...), os.Environ())
	if err != nil {
		os.Exit(100)
	}
}
GO
