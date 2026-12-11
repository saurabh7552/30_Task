#!/bin/bash
# run_one.sh BINDIR CORPUS KIND TOOL INPUT ARGS
# Runs one corpus case: BINDIR/TOOL ARGS < CORPUS/inputs/INPUT, in a fresh directory.
# Prints the canonical result: the exit code, and (kind "out") standard output.
# Kind "rc" compares the exit code only (for commands whose stdout names a temp file).
# stderr is never part of the result.
set -u
BINDIR=$1 CORPUS=$2 KIND=$3 TOOL=$4 INPUT=$5 ARGS=$6
W=$(mktemp -d "${TMPDIR:-/tmp}/sqlcase.XXXXXX")
trap 'rm -rf "$W"' EXIT
cd "$W"
export NO_COLOR=1 TERM=dumb HOME="$W"
# ARGS is a whitespace-separated list (no argument in the corpus contains spaces)
# shellcheck disable=SC2086
timeout 30 "$BINDIR/$TOOL" $ARGS < "$CORPUS/inputs/$INPUT" > "$W/stdout" 2>/dev/null
echo "exit: $?"
if [ "$KIND" = out ]; then
  echo "stdout: $(wc -c < "$W/stdout") bytes"
  cat "$W/stdout"
fi
