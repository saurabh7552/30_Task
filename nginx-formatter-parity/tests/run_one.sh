#!/bin/bash
# run_one.sh BIN CORPUS KIND INPUT ARGS
# Runs one corpus case with BIN in a fresh directory and prints its canonical result:
#   exit code; stdout (kinds stdin and check, and any case run with --check); the resulting tree (kinds file, check, dir):
#   every path, sorted, with its bytes (files) or link target (symlinks).
# stderr is never part of the result.
set -u
BIN=$1 CORPUS=$2 KIND=$3 INPUT=$4 ARGS=$5
W=$(mktemp -d "${TMPDIR:-/tmp}/nfcase.XXXXXX")
trap 'rm -rf "$W"' EXIT
mkdir -p "$W/run"
case "$KIND" in
  file|check) cp -P "$CORPUS/inputs/$INPUT" "$W/run/" ;;
  dir) cp -RP "$CORPUS/inputs/$INPUT" "$W/run/conf" ;;
  stdin) : ;;
  *) echo "bad kind $KIND"; exit 2 ;;
esac
cd "$W/run"
export NO_COLOR=1 TERM=dumb HOME="$W"
# ARGS is a whitespace-separated list (no argument in the corpus contains spaces)
# shellcheck disable=SC2086
if [ "$KIND" = stdin ]; then
  timeout 30 "$BIN" $ARGS < "$CORPUS/inputs/$INPUT" > "$W/stdout" 2>/dev/null
else
  timeout 30 "$BIN" $ARGS < /dev/null > "$W/stdout" 2>/dev/null
fi
rc=$?
echo "exit: $rc"
if [ "$KIND" = stdin ] || [ "$KIND" = check ] || [[ " $ARGS " == *" --check "* ]]; then
  echo "stdout: $(wc -c < "$W/stdout") bytes"
  cat "$W/stdout"
  echo
  echo "--- end stdout"
fi
if [ "$KIND" != stdin ]; then
  find . -mindepth 1 \( -type f -o -type l \) | LC_ALL=C sort | while IFS= read -r p; do
    if [ -L "$p" ]; then
      echo "link: $p -> $(readlink "$p")"
    else
      echo "file: $p ($(wc -c < "$p") bytes)"
      cat "$p"
      echo
      echo "--- end $p"
    fi
  done
fi
