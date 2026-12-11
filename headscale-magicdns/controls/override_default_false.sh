#!/bin/bash
# Control (must score 0): everything, but override_local_dns defaults to false ("MagicDNS needs no nameservers" read literally).
source "$(dirname "${BASH_SOURCE[0]}")/_lib.sh"
sub hscontrol/types/config.go 'viper\.SetDefault\("dns\.override_local_dns", true\)' 'viper.SetDefault("dns.override_local_dns", false)'
