#!/bin/bash
set -e
cd /workspace/repo
patch -p1 < /solution/upstream.patch
