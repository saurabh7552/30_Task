#!/bin/bash
# Control (must score 0): everything, but a hostname reported later by the client never changes the given name.
source "$(dirname "${BASH_SOURCE[0]}")/_lib.sh"
sub hscontrol/types/node.go 'if node\.GivenNameHasBeenChanged\(\) \{\s*node\.GivenName = util\.ConvertWithFQDNRules\(hostInfo\.Hostname\)\s*\}' '_ = node.GivenNameHasBeenChanged'
