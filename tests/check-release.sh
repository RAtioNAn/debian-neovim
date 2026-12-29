#!/usr/bin/env bash
# Unit tests for scripts/check-release.sh.
set -euo pipefail
cd "$(dirname "$0")/.."
failed=0

# expect NAME EXPECTED UPSTREAM OWN LIVE REBUILD
expect() {
  local got
  got=$(scripts/check-release.sh "$3" "$4" "$5" "$6" | paste -sd' ' -)
  if [ "$got" = "$2" ]; then
    echo "ok   $1"
  else
    printf 'FAIL %s\n  want: %s\n  got:  %s\n' "$1" "$2" "$got"
    failed=1
  fi
}

expect "first release" \
  "build=true version=0.13.0 revision=1 release=0.13.0-1 publish=true" \
  $'nightly\nstable\nv0.13.0\nv0.12.7' "" "" false
expect "new upstream version" \
  "build=true version=0.13.1 revision=1 release=0.13.1-1 publish=true" \
  $'v0.13.1\nv0.13.0' "0.13.0-2" "0.13.0-2" false
expect "nothing new" \
  "build=false version=0.13.0 revision=1 release=0.13.0-1 publish=false" \
  $'v0.13.0\nv0.12.7' "0.13.0-1" "0.13.0-1" false
expect "maintenance release listed first is not a downgrade" \
  "build=false version=0.13.0 revision=1 release=0.13.0-1 publish=false" \
  $'v0.12.8\nv0.13.0' "0.13.0-1" "0.13.0-1" false
expect "never build below what is published" \
  "build=false version=0.13.0 revision=1 release=0.13.0-1 publish=false" \
  "v0.12.8" "0.13.0-1" "0.13.0-1" true
expect "0.10 is newer than 0.9" \
  "build=true version=0.10.0 revision=1 release=0.10.0-1 publish=true" \
  $'v0.9.5\nv0.10.0' "0.9.5-1" "0.9.5-1" false
expect "rebuild bumps the highest revision" \
  "build=true version=0.13.0 revision=11 release=0.13.0-11 publish=true" \
  "v0.13.0" $'0.13.0-9\n0.13.0-10' "0.13.0-10" true
expect "stale site is republished without a build" \
  "build=false version=0.13.0 revision=1 release=0.13.0-1 publish=true" \
  "v0.13.0" $'0.13.0-1\n0.12.7-1' "0.12.7-1" false
expect "deleted release is rebuilt above the published revision" \
  "build=true version=0.13.0 revision=4 release=0.13.0-4 publish=true" \
  "v0.13.0" "" "0.13.0-3" false
expect "rebuild after a deletion skips the published revision" \
  "build=true version=0.13.0 revision=11 release=0.13.0-11 publish=true" \
  "v0.13.0" "0.13.0-9" "0.13.0-10" true
expect "new upstream version after a deletion" \
  "build=true version=0.13.1 revision=1 release=0.13.1-1 publish=true" \
  "v0.13.1" "" "0.13.0-3" false
expect "unreadable site version is ignored" \
  "build=false version=0.13.0 revision=1 release=0.13.0-1 publish=true" \
  "v0.13.0" "0.13.0-1" "<html>" false
expect "tags without a leading v" \
  "build=true version=0.16.1 revision=1 release=0.16.1-1 publish=true" \
  $'0.16.1\n0.16.0\n0.9.9' "0.16.0-2" "0.16.0-2" false
expect "a project that changes the form of its tags" \
  "build=true version=0.17.0 revision=1 release=0.17.0-1 publish=true" \
  $'v0.17.0\n0.16.1' "0.16.1-1" "0.16.1-1" false
expect "a version with two parts" \
  "build=true version=0.70 revision=1 release=0.70-1 publish=true" \
  $'v0.70\nv0.69.0' "0.69.0-2" "0.69.0-2" false
expect "nothing new after a version with two parts" \
  "build=false version=0.70 revision=1 release=0.70-1 publish=false" \
  $'v0.70\nv0.69.0' $'0.70-1\n0.69.0-2' "0.70-1" false
expect "rebuild of a version with two parts" \
  "build=true version=0.70 revision=2 release=0.70-2 publish=true" \
  "v0.70" $'0.70-1\n0.69.0-2' "0.70-1" true
expect "a fix for a version with two parts" \
  "build=true version=0.70.1 revision=1 release=0.70.1-1 publish=true" \
  $'v0.70.1\nv0.70' "0.70-2" "0.70-2" false
expect "nightly and release candidate tags are ignored" \
  "build=false version=0.16.1 revision=1 release=0.16.1-1 publish=false" \
  $'nightly-10234567890\n0.17.0-rc.1\n0.16.1' "0.16.1-1" "0.16.1-1" false

if scripts/check-release.sh "nightly" "" "" false >/dev/null 2>&1; then
  echo "FAIL no stable upstream release must be an error"
  failed=1
else
  echo "ok   no stable upstream release is an error"
fi
exit "$failed"
