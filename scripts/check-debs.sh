#!/usr/bin/env bash
# Check that a release has only the package it was built for. A build runs code of other
# projects, and a second package from there, such as neovim, would reach all its users.
# This runs where that code never does, and only reads the fields of the packages.
#
# Usage: check-debs.sh DIR PACKAGE RELEASE DEBIAN    (debs btm 0.16.1-1 13)
set -euo pipefail

expected="$2 $3~deb$4"
architectures=
for deb in "$1"/*.deb; do
  # shellcheck disable=SC2016 # fields of dpkg-deb
  got=$(dpkg-deb --show --showformat='${Package} ${Version}' "$deb")
  if [ "$got" != "$expected" ]; then
    echo "error: ${deb@Q} is ${got@Q}, expected '$expected'" >&2
    exit 1
  fi
  architectures+="$(dpkg-deb --field "$deb" Architecture) "
done

case $architectures in
  "all " | "amd64 arm64 " | "arm64 amd64 ") ;;
  *)
    echo "error: $expected is for ${architectures@Q}, expected 'amd64 arm64' or 'all'" >&2
    exit 1
    ;;
esac
echo "ok: $expected for $architectures"
