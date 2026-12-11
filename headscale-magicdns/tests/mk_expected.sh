#!/bin/bash
# Records tests/expected.json from the reference binary inside the task image (run once when the corpus changes).
#   bash tests/mk_expected.sh   (from the task directory, docker required)
set -eu
T=$(cd "$(dirname "$0")/.." && pwd)
docker run --rm --network none --cpus 2 -v "$T/tests":/tests originbench/headscale-magicdns:0.1.0 \
  /opt/probe/dnsprobe -batch /tests/corpus -record /tests/expected.json -parallel 4 -retries 0 /opt/reference/headscale
