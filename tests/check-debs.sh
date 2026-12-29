#!/usr/bin/env bash
# Unit tests for scripts/check-debs.sh.
set -euo pipefail
cd "$(dirname "$0")/.."
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
failed=0

# deb DIR PACKAGE VERSION ARCHITECTURE [FILE]
deb() {
  mkdir -p "$work/$1" "$work/root/DEBIAN"
  printf 'Package: %s\nVersion: %s\nArchitecture: %s\nMaintainer: a <a@b.c>\nDescription: test\n' \
    "$2" "$3" "$4" >"$work/root/DEBIAN/control"
  dpkg-deb --build "$work/root" "$work/$1/${5:-$2_$4}.deb" >/dev/null
}

# expect NAME ok|error DIR
expect() {
  local got=ok
  scripts/check-debs.sh "$work/$3" btm 0.16.1-2 13 >"$work/log" 2>&1 || got=error
  if [ "$got" = "$2" ]; then
    echo "ok   $1"
  else
    echo "FAIL $1: $got, expected $2: $(<"$work/log")"
    failed=1
  fi
}

for dir in both one another-package another-file another-version another-debian; do
  deb $dir btm 0.16.1-2~deb13 amd64
done
expect "one architecture is missing" error one
for dir in both another-package another-file; do
  deb $dir btm 0.16.1-2~deb13 arm64
done
expect "both architectures" ok both
deb another-package neovim 0.13.0-99~deb13 amd64
expect "a second package" error another-package
deb another-file neovim 0.13.0-99~deb13 arm64 btm_arm64
expect "another package under the right file name" error another-file
deb another-version btm 9.0.0-1~deb13 arm64
expect "another version" error another-version
deb another-debian btm 0.16.1-2~deb12 arm64
expect "another Debian release" error another-debian
deb twice btm 0.16.1-2~deb13 amd64
deb twice btm 0.16.1-2~deb13 amd64 again
expect "the same architecture twice" error twice
deb all btm 0.16.1-2~deb13 all
expect "one package for all architectures" ok all
mkdir "$work/none"
expect "no packages" error none
echo broken >"$work/none/btm.deb"
expect "not a package" error none
exit "$failed"
