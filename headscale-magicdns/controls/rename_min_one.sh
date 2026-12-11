#!/bin/bash
# Control (must score 0): everything, but manual renames accept one-character (and empty) names.
source "$(dirname "${BASH_SOURCE[0]}")/_lib.sh"
sub hscontrol/util/dns.go 'if len\(name\) < 2 \{\n\t\treturn errors\.New\("name must be at least 2 characters long"\)\n\t\}' 'if false {
		return errors.New("name must be at least 2 characters long")
	}'
