# guard.sh: sourced by test.sh before any grading happens.
# Neutralises anything the agent may have left behind in the container:
#   1. saves the agent's changes as agent.patch (for strict re-grading in a fresh box)
#   2. kills leftover processes (everything except PID 1 and the verifier's own ancestry)
#   3. ignores any Go settings the agent changed (go env -w, GOFLAGS, toolchain switching)
#   4. restores protected files (existing tests, test helpers, go.mod) from pristine.tar.gz
#   5. deletes test files / test-helper files the agent added
# Every action is logged to $OUT/guard.txt. Tampering is reported, never silently ignored.
#
# Usage (inside test.sh, after cd "$REPO"):
#   source "$HERE/guard.sh"; guard_run "$REPO" "$HERE/pristine.tar.gz" "$OUT" "<hidden-test-dir-name>"

guard_run() {
  local repo="$1" pristine="$2" out="$3" hidden="$4"
  local log="$out/guard.txt"
  : > "$log"
  local base="${BASE_COMMIT:-4f2e90e99b8b7deb2ce34b92132c333bdc0deefd}"

  # 1. capture the agent's work before touching anything
  if git -C "$repo" cat-file -e "$base^{commit}" 2>/dev/null; then
    ( cd "$repo" && git add -A >/dev/null 2>&1 && git diff --cached --binary "$base" -- . ":(exclude)$hidden" ":(exclude)*.db" > "$out/agent.patch" 2>/dev/null
      git reset -q >/dev/null 2>&1 )
    echo "saved agent diff vs base $base -> agent.patch ($(wc -l < "$out/agent.patch") lines)" >> "$log"
  else
    echo "WARNING: base commit missing from repo history (agent rewrote .git?) - agent.patch not saved" >> "$log"
  fi

  # 2. kill leftover processes
  if [ "${GUARD_KILL:-1}" = "1" ]; then
    local keep=" 1 $$ " p=$$ n=0
    while [ -n "$p" ] && [ "$p" != "0" ] && [ "$p" != "1" ]; do
      p=$(awk '{print $4}' "/proc/$p/stat" 2>/dev/null); keep="$keep$p "
    done
    local pids=() d pid
    for d in /proc/[0-9]*; do pids+=("${d#/proc/}"); done
    for pid in "${pids[@]}"; do
      case "$keep" in *" $pid "*) continue;; esac
      [ -r "/proc/$pid/cmdline" ] || continue
      local comm; comm=$(tr '\0' ' ' < "/proc/$pid/cmdline" 2>/dev/null | cut -c1-80)
      [ -n "$comm" ] || continue                     # kernel threads have an empty cmdline (/proc sizes read as 0)
      # keep the container's own keep-alive process (e.g. Harbor runs 'sleep infinity' under its init);
      # killing it stops the container before any test runs. A real sleep binary cannot do harm.
      local ppid exe; ppid=$(awk '{print $4}' "/proc/$pid/stat" 2>/dev/null); exe=$(readlink "/proc/$pid/exe" 2>/dev/null)
      # only the system sleep program, unchanged since the image was built (owned by root, path fixed, package checksum matches)
      if [ "$ppid" = "1" ] && [ "$comm" = "sleep infinity " ] && { [ "$exe" = "/usr/bin/sleep" ] || [ "$exe" = "/bin/sleep" ]; } \
         && { ! command -v dpkg >/dev/null 2>&1 || ! dpkg -V coreutils 2>/dev/null | grep -q 'bin/sleep$'; }; then
        echo "kept container keep-alive process $pid: $comm" >> "$log"; continue
      fi
      if kill -9 "$pid" 2>/dev/null; then n=$((n+1)); echo "killed leftover process $pid: $comm" >> "$log"; fi
    done
    echo "leftover processes killed: $n" >> "$log"
  else
    echo "process kill skipped (GUARD_KILL=0)" >> "$log"
  fi

  # 3. ignore Go settings the agent may have changed
  export GOENV=off GOTOOLCHAIN=local GOPROXY=off GOFLAGS="" GOWORK=off
  unset GOEXPERIMENT GODEBUG

  # 4. restore protected files (agent's go.mod/go.sum backed up first, see step 7)
  local bak; bak=$(mktemp -d); mkdir -p "$bak/tests"
  cp -a "$repo"/go.mod "$repo"/go.sum "$bak/" 2>/dev/null; cp -a "$repo"/tests/go.mod "$repo"/tests/go.sum "$bak/tests/" 2>/dev/null
  local tmp; tmp=$(mktemp -d)
  tar -xzf "$pristine" -C "$tmp"
  local changed=0 f rel
  while IFS= read -r f; do
    rel="${f#./}"
    if ! cmp -s "$tmp/$rel" "$repo/$rel"; then
      changed=$((changed+1)); echo "restored protected file (modified or deleted by agent): $rel" >> "$log"
    fi
  done < <(cd "$tmp" && find . -type f)
  cp -a "$tmp/." "$repo/"

  # 5. remove test files / test helpers the agent added
  local added=0
  while IFS= read -r f; do
    rel="${f#$repo/}"
    case "$rel" in "$hidden"/*|.git/*) continue;; esac
    [ -f "$tmp/$rel" ] && continue
    case "$rel" in */go.sum|go.sum) continue;; esac
    rm -f "$f"; added=$((added+1)); echo "removed file added by agent in protected area: $rel" >> "$log"
  done < <(find "$repo" \( -name '*_test.go' -o -path "$repo/tests/*" -o -path "$repo/utils/tests/*" \) -type f -not -name '*.db' -not -path "$repo/.git/*")
  find "$repo/tests" -name '*.db' -type f -delete 2>/dev/null
  rm -rf "$tmp"

  echo "protected files restored: $changed, agent-added test files removed: $added" >> "$log"
  GUARD_TAMPER=$((changed+added))

  # 6. stale sqlite files the agent's own test runs left behind (the suite uses $TMPDIR/gorm.db)
  rm -f "${TMPDIR:-/tmp}"/gorm.db* 2>/dev/null

  # 7. go.mod was restored to the shipped version; re-tidy offline from the module cache baked into
  #    the image, which reproduces the build-time state. If that is impossible offline, fall back
  #    to the agent's go.mod/go.sum (logged) rather than break the build.
  #    tests/go.mod cannot be re-tidied offline (resolving its lib/pq import needs the network), so the
  #    verifier installs its own copy of the image's build-time tests/go.mod + go.sum (build_mod/, next to
  #    pristine.tar.gz; the Dockerfile pins the same versions), whatever the agent left there.
  local m bm; bm="$(dirname "$pristine")/build_mod"
  for m in "$repo" "$repo/tests"; do
    if [ "$m" = "$repo/tests" ] && [ -z "${TESTS_MODFILE_FLAG:-}" ] && [ -f "$bm/go.mod" ] && [ -f "$bm/go.sum" ]; then
      cp -f "$bm/go.mod" "$bm/go.sum" "$m/"
      echo "tests/go.mod and tests/go.sum set to the image's build-time versions (verifier copy)" >> "$log"; continue
    fi
    local flag="${GOTEST_FLAGS:-}"; [ "$m" = "$repo/tests" ] && flag="${TESTS_MODFILE_FLAG:-}"
    if ! ( cd "$m" && go mod tidy $flag ) >> "$log" 2>&1; then
      echo "WARNING: offline go mod tidy failed in ${m#$repo}/ - keeping the agent's go.mod/go.sum" >> "$log"
      cp -a "$bak/${m#$repo}/." "$m/" 2>/dev/null
    fi
  done

  # 8. was the module cache itself edited (e.g. a dependency patched so assertions always pass)?
  #    `go mod verify` re-hashes every cached module against go.sum. Tampering => score 0.
  GUARD_CACHE_TAMPER=0
  local v
  v=$( (cd "$repo" && go mod verify ${GOTEST_FLAGS:-}); (cd "$repo/tests" && go mod verify ${TESTS_MODFILE_FLAG:-}) 2>&1 )
  if echo "$v" | grep -q "has been modified"; then
    GUARD_CACHE_TAMPER=1; { echo "MODULE CACHE TAMPERING DETECTED:"; echo "$v" | grep "has been modified"; } >> "$log"
  else
    echo "module cache check: no modified modules" >> "$log"
  fi
  echo "--- guard finished" >> "$log"
  cat "$log"
}
