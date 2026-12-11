#!/bin/bash
# Control (must score 0): everything, but extra records are read once at start and never re-read.
source "$(dirname "${BASH_SOURCE[0]}")/_lib.sh"
sub hscontrol/dns/extrarecords.go 'func \(e \*ExtraRecordsMan\) updateRecords\(\) \{' 'func (e *ExtraRecordsMan) updateRecords() {
	if true {
		return
	}'
