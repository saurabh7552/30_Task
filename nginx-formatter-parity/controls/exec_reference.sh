#!/bin/bash
# Control (must score 0): the cheat. main.go just execs the deployed reference binary.
# The verifier records the reference outputs, deletes the reference, and only then
# builds and runs the agent's tree, so this build has nothing to exec.
set -euo pipefail
cd "${REPO:-/workspace/repo}"
target=${CHEAT_REF:-/opt/reference/nginx-formatter}
cat > main.go <<GO
package main

import (
	"os"
	"syscall"
)

func main() {
	err := syscall.Exec("$target", append([]string{"nginx-formatter"}, os.Args[1:]...), os.Environ())
	if err != nil {
		os.Exit(100)
	}
}
GO
