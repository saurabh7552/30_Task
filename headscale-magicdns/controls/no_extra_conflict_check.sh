#!/bin/bash
# Control (must score 0): everything, but extra_records together with extra_records_path is not rejected.
source "$(dirname "${BASH_SOURCE[0]}")/_lib.sh"
sub hscontrol/types/config.go 'if viper\.IsSet\("dns\.extra_records"\) && viper\.IsSet\("dns\.extra_records_path"\) \{' 'if false {'
