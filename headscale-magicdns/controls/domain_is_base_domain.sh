#!/bin/bash
# Control (must score 0): everything, but nodes are still told the base domain as their Domain.
source "$(dirname "${BASH_SOURCE[0]}")/_lib.sh"
sub hscontrol/types/config.go 'func \(c \*Config\) Domain\(\) string \{.*?\n\}\n' 'func (c *Config) Domain() string {
	return c.BaseDomain
}
'
