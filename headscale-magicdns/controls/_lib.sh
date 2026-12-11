# Shared by the controls: apply the complete upstream change (solution/solve.sh), then break one piece.
set -euo pipefail
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
cd "${REPO:-/workspace/repo}"
SOLVE=${SOLVE:-$HERE/../solution/solve.sh}
REPO=$PWD bash "$SOLVE"
# sub FILE 'perl-regex' 'replacement'  (whole file, dot matches newline); fails if nothing changed
sub() {
  local f=$1 pat=$2 rep=$3
  local before; before=$(sha256sum "$f" | cut -d' ' -f1)
  PAT="$pat" REP="$rep" perl -0pi -e 'BEGIN{$p=$ENV{PAT};$r=$ENV{REP}} s/$p/$r/s' "$f"
  [ "$before" != "$(sha256sum "$f" | cut -d' ' -f1)" ] || { echo "control edit had no effect on $f" >&2; exit 1; }
}
