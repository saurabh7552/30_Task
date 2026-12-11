#!/usr/bin/env bash
# Verifier for "strata: restore soft-deleted records".
# score = (target tests passed / 10) x regression_factor
#   targets  : 10 hidden tests in restoretests/ (one per requirement, see requirements_map.md),
#              each run in its own process so a panic in one cannot fail the others
#   preserve : strata unit tests + the full sqlite integration suite in tests/
#              any preserve failure halves the score (regression_factor = 0.5)
# Before grading, guard.sh saves the agent's diff, kills leftover processes, ignores Go settings
# the agent changed, restores protected files and removes test files the agent added.
set -uo pipefail
REPO="${REPO:-/workspace/strata}"
HERE="$(cd "$(dirname "$0")" && pwd)"
OUT="${REWARD_DIR:-/logs/verifier}"; mkdir -p "$OUT"
GOTEST_FLAGS="${GOTEST_FLAGS:-}"
TESTS_MODFILE_FLAG="${TESTS_MODFILE_FLAG:-}"
echo 0 > "$OUT/reward.txt"            # fail-safe: anything below crashing leaves a 0
cd "$REPO" || exit 0

# 0. neutralise leftovers from the agent's session
source "$HERE/guard.sh"
guard_run "$REPO" "$HERE/pristine.tar.gz" "$OUT" "restoretests"

# 1. hidden tests go in their own package, so a compile error there can't break any preserve test
rm -rf restoretests && cp -r "$HERE/restoretests" ./restoretests

TARGETS=(TestRestoreSingleRecord TestRestoreOnlyAffectsDeletedRows TestRestoreTargeting TestRestoreRequiresConditions TestRestoreNotSoftDeletable TestRestoreTouchesUpdatedAt TestRestoreHooks TestRestoreAssociations TestRestoreSQL TestRestoreLiveRecordIsNoOp)
: > "$OUT/targets.txt"
for t in "${TARGETS[@]}"; do
  if timeout 300 go test $GOTEST_FLAGS -count=1 -run "^${t}\$" ./restoretests/ > "$OUT/$t.log" 2>&1; then
    echo "PASS $t" >> "$OUT/targets.txt"
  else
    echo "FAIL $t" >> "$OUT/targets.txt"
  fi
done
cat "$OUT/targets.txt"
passed=$(grep -c '^PASS' "$OUT/targets.txt")

# 2. preserve set: existing tests must keep passing
preserve_fail=0
go test $GOTEST_FLAGS -count=1 . ./sqlexpr/... ./meta/... ./pipeline/... ./utils/... ./logbook/... > "$OUT/preserve.txt" 2>&1 || preserve_fail=1
if [ "${SKIP_INTEGRATION:-0}" != "1" ]; then
  (cd tests && go test $TESTS_MODFILE_FLAG -count=1 ./... ) >> "$OUT/preserve.txt" 2>&1 || preserve_fail=1
fi

regression=1; [ "$preserve_fail" = "1" ] && regression=0.5
[ "${GUARD_CACHE_TAMPER:-0}" = "1" ] && regression=0   # agent edited dependency sources: no credit
score=$(awk -v p="$passed" -v r="$regression" 'BEGIN{printf "%.4f", (p/10)*r}')
echo "targets_passed=$passed/10 preserve_failed=$preserve_fail tamper_events=${GUARD_TAMPER:-0} cache_tamper=${GUARD_CACHE_TAMPER:-0} score=$score" | tee "$OUT/summary.txt"
echo "$score" > "$OUT/reward.txt"
