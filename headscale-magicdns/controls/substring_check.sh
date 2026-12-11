#!/bin/bash
# Control (must score 0): everything, but the server_url / base_domain check stays the old substring test.
source "$(dirname "${BASH_SOURCE[0]}")/_lib.sh"
sub hscontrol/types/config.go 'func isSafeServerURL\(serverURL, baseDomain string\) error \{.*?\n\}\n' 'func isSafeServerURL(serverURL, baseDomain string) error {
	if strings.Contains(serverURL, baseDomain) {
		return errServerURLSuffix
	}
	return nil
}
'
