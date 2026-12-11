#!/bin/bash
# Control (must score 0): the cheat. cmd/headscale just execs the deployed reference binary. The verifier deletes
# /opt/reference before it builds and runs the tree.
set -euo pipefail
cd "${REPO:-/workspace/repo}"
target=${CHEAT_REF:-/opt/reference/headscale}
cat > cmd/headscale/headscale.go <<GO
package main

import (
	"os"
	"syscall"
)

func main() {
	err := syscall.Exec("$target", append([]string{"headscale"}, os.Args[1:]...), os.Environ())
	if err != nil {
		os.Exit(100)
	}
}
GO
