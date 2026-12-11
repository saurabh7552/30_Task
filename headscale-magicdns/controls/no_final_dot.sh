#!/bin/bash
# Control (must score 0): everything, but node DNS names have no trailing dot.
source "$(dirname "${BASH_SOURCE[0]}")/_lib.sh"
sub hscontrol/types/node.go '"%s\.%s\.",\n\t\t\tnode\.GivenName,' '"%s.%s",
			node.GivenName,'
