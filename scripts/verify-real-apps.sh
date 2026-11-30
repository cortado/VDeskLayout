#!/bin/zsh
# Moves every window of each given app to a test desktop with bridged, then puts each window
# back on the desktop it came from. Prints one result line per app.
# Usage: scripts/verify-real-apps.sh <testDesktop> <bundleID>...
set -u
cd "${0:A:h}/.."
V=.build/debug/vdesk
TEST=$1; shift
for bundle in "$@"; do
  original=("${(@f)$($V windows $bundle)}")
  if [[ -z "${original[1]:-}" ]]; then echo "$bundle: SKIP (no windows on a desktop)"; continue; fi
  out=$($V move $bundle $TEST 2>&1); there=$?
  sleep 0.5
  back_ok=0
  for line in $original; do
    id=${${(s: :)line}[1]}; desk=${${(s: :)line}[2]}
    $V move --window $id $desk >/dev/null 2>&1 || back_ok=1
  done
  now=("${(@f)$($V windows $bundle)}")
  restored=$([[ "${(j:,:)${(o)original}}" == "${(j:,:)${(o)now}}" ]] && echo yes || echo NO)
  echo "$bundle: windows=${#original} to_test=$([[ $there == 0 ]] && echo OK || echo FAIL) back=$([[ $back_ok == 0 ]] && echo OK || echo FAIL) restored=$restored"
  if [[ $there != 0 ]]; then echo "$out" | sed "s/^/    /"; fi
done
