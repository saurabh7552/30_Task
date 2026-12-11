#!/bin/bash
# Control (must score 0): everything, but invalid characters in a hostname are replaced by "-" (old rule) instead of dropped.
source "$(dirname "${BASH_SOURCE[0]}")/_lib.sh"
sub hscontrol/util/dns.go 'invalidDNSRegex\.ReplaceAllString\(name, ""\)' 'invalidDNSRegex.ReplaceAllString(name, "-")'
