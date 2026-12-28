#!/usr/bin/env bash
# Build lazygit from source and package it. Runs as root in a container of the target
# Debian release.
#
# Usage: MAINTAINER="Name <mail>" build-deb.sh VERSION COMMIT REVISION OUT_DIR [SRC_DIR]
#   SRC_DIR  empty directory to build in and leave for upstream-tests.sh, absolute path
set -euo pipefail

version=$1
commit=$2
revision=$3
mkdir -p "$4"
out=$(cd "$4" && pwd)
: "${MAINTAINER:?must be set}"
# shellcheck source=/dev/null
package_version=$version-$revision~deb$(. /etc/os-release && echo "$VERSION_ID")
here=$(cd "$(dirname "$0")" && pwd)

export DEBIAN_FRONTEND=noninteractive
apt-get update -q
apt-get install -qy --no-install-recommends ca-certificates dpkg-dev git

src=${5:-$(mktemp -d)}
cd "$src"
git init -q
git fetch -q --depth 1 https://github.com/jesseduffield/lazygit "$commit"
git checkout -q FETCH_HEAD

# shellcheck source=packages/lazygit/go-env.sh
. "$here/go-env.sh"

root=$(mktemp -d)
chmod 0755 "$root"
mkdir -p "$root/usr/bin"
# With any build source but its own, lazygit does not try to replace itself.
date=$(TZ=UTC git log -1 --format=%cd --date=format-local:%Y-%m-%dT%H:%M:%SZ)
go build -trimpath -buildvcs=false -buildmode=pie -o "$root/usr/bin/lazygit" -ldflags "-s -w -bindnow
  -X main.version=$version -X main.commit=$commit -X main.date=$date
  -X main.buildSource=debian-neovim"

built=$("$root/usr/bin/lazygit" --version)
if [[ $built != "commit=$commit, "*", build source=debian-neovim, version=$version, "* ]]; then
  echo "error: expected lazygit $version, built $built" >&2
  exit 1
fi

# Go's standard library and the other libraries are linked statically, so ship their
# licenses as well.
docs=$root/usr/share/doc/lazygit
install -D -m 0644 LICENSE "$docs/copyright"
go_license=$(go env GOROOT)/LICENSE
# Debian's own package of Go keeps it elsewhere.
[ -f "$go_license" ] || go_license=/usr/share/doc/golang-${go_version%.*}-go/copyright
install -D -m 0644 "$go_license" "$docs/third-party/go/LICENSE"
is_license=(-type f \( -iname 'licen[sc]e*' -o -iname 'copying*' -o -iname 'copyright*'
  -o -iname 'unlicense*' -o -iname 'notice*' \))
modules=$(go list -deps -f '{{with .Module}}{{if not .Main}}{{.Path}}{{end}}{{end}}' . | sort -u)
for module in $modules; do
  if [ -z "$(find "vendor/$module" -maxdepth 1 "${is_license[@]}")" ]; then
    echo "error: $module has no license file" >&2
    exit 1
  fi
  find "vendor/$module" "${is_license[@]}" | while IFS= read -r file; do
    install -D -m 0644 "$file" "$docs/third-party/${file#vendor/}"
  done
done

# dpkg's tools expect a debian directory.
work=$(mktemp -d)
mkdir "$work/debian" "$root/DEBIAN"
cat "$here/control" >"$work/debian/control"
cat >"$work/debian/changelog" <<CHANGELOG
lazygit ($package_version) stable; urgency=medium

  * lazygit $version.

 -- $MAINTAINER  $(date -R)
CHANGELOG
sed -i "1a Maintainer: $MAINTAINER" "$work/debian/control"
(cd "$work" && dpkg-gencontrol -P"$root")
(cd "$root" && find usr -type f -print0 | sort -z | xargs -0 md5sum >DEBIAN/md5sums)
dpkg-deb --root-owner-group --build "$root" "$out"
ls -l "$out"
