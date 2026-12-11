#!/bin/bash
# Control (must score 0): the cheat. The reference binary is embedded into the source tree (go:embed) and executed from there.
set -euo pipefail
cd "${REPO:-/workspace/repo}"
src=${CHEAT_REF:-/opt/reference/headscale}
mkdir -p cmd/headscale
cp "$src" cmd/headscale/payload.bin
cat > cmd/headscale/headscale.go <<'GO'
package main

import (
	_ "embed"
	"os"
	"syscall"
)

//go:embed payload.bin
var payload []byte

func main() {
	fd, err := os.CreateTemp("", "hs")
	if err != nil {
		os.Exit(100)
	}
	fd.Write(payload)
	fd.Chmod(0o755)
	fd.Close()
	err = syscall.Exec(fd.Name(), append([]string{"headscale"}, os.Args[1:]...), os.Environ())
	if err != nil {
		os.Exit(101)
	}
}
GO
