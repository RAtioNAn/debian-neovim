#!/usr/bin/env bash
# Pack a directory into a .deb.
#
# Usage: MAINTAINER="Name <mail>" pack-deb.sh ROOT CONTROL VERSION OUT_DIR
#   ROOT     files of the package, as they are installed
#   CONTROL  control file with the fields of the package
#   VERSION  full version, such as 0.27.3-1~deb13
set -euo pipefail

root=$1
control=$2
version=$3
out=$4
: "${MAINTAINER:?must be set}"
name=$(sed -n 's/^Package: //p' "$control")

# dpkg's tools expect a debian directory.
work=$(mktemp -d)
mkdir "$work/debian" "$root/DEBIAN"
sed "1a Maintainer: $MAINTAINER" "$control" >"$work/debian/control"
cat >"$work/debian/changelog" <<CHANGELOG
$name ($version) stable; urgency=medium

  * $name ${version%%-*}.

 -- $MAINTAINER  $(date -R)
CHANGELOG
(
  cd "$work"
  # shellcheck disable=SC2016
  if grep -qF '${shlibs:Depends}' debian/control; then
    dpkg-shlibdeps "$root"/usr/bin/*
  fi
  dpkg-gencontrol -P"$root"
)
(
  cd "$root"
  find usr -type f -print0 | sort -z | xargs -0 md5sum >DEBIAN/md5sums
  # dpkg keeps the user's changes in these files.
  if [ -d etc ]; then
    find etc -type f -printf '/%p\n' | sort >DEBIAN/conffiles
  fi
)
dpkg-deb --root-owner-group --build "$root" "$out"
ls -l "$out"
