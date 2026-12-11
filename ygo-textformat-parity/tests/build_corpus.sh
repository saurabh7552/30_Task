#!/bin/bash
# Authoring-time pipeline (not used by the verifier). Runs inside the task image with:
#   /base   read-only checkout of the base commit      /target  read-only checkout of the target commit
#   /tests  this tests/ directory                      /out     writable output directory
# Env: FIRST (first seed), COUNT, SENSITIVE, REGRESS.
set -euo pipefail
FIRST=${FIRST:-1}; COUNT=${COUNT:-4000}; SENSITIVE=${SENSITIVE:-300}; REGRESS=${REGRESS:-100}
export GOFLAGS=-buildvcs=false GOPROXY=off GOTOOLCHAIN=local CGO_ENABLED=0
mkdir -p /out

node /tests/gen_corpus.js "$FIRST" "$COUNT" /out/candidates.json

build() { # name srcdir
  rm -rf "/tmp/$1" && mkdir -p "/tmp/$1" && (cd "$2" && tar --exclude=.git -cf - .) | (cd "/tmp/$1" && tar -xf -)
  mkdir -p "/tmp/$1/zzdriver" && cp /tests/driver/main.go "/tmp/$1/zzdriver/main.go"
  (cd "/tmp/$1" && go build -o "/out/driver-$1" ./zzdriver)
}
build base /base
build target /target

for n in base target; do
  "/out/driver-$n" /out/candidates.json "/out/results-$n.json"
  node /tests/check.js /out/candidates.json "/out/results-$n.json" "/out/report-$n.json" | head -12
done

node /tests/select.js /out/candidates.json /out/report-target.json /out/report-base.json /out/cases.json "$SENSITIVE" "$REGRESS"
