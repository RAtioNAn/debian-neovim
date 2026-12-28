#!/usr/bin/env bash
# Build bottom from source and package it. Runs as root in a container of the target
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
scripts=$(cd "$here/../../scripts" && pwd)

export DEBIAN_FRONTEND=noninteractive
apt-get update -q
apt-get install -qy --no-install-recommends ca-certificates git

src=${5:-$(mktemp -d)}
cd "$src"
git init -q
git fetch -q --depth 1 https://github.com/ClementTsang/bottom "$commit"
git checkout -q FETCH_HEAD

# shellcheck source=scripts/rust-env.sh
. "$scripts/rust-env.sh"
# Also writes the manual page and the completions.
BTM_GENERATE=1 cargo build --release --locked

built=$(./target/release/btm --version)
if [ "$built" != "bottom $version" ]; then
  echo "error: expected bottom $version, built $built" >&2
  exit 1
fi

root=$(mktemp -d)
chmod 0755 "$root"
share=$root/usr/share
install -D -m 0755 target/release/btm "$root/usr/bin/btm"
strip --strip-unneeded "$root/usr/bin/btm"

generated=target/tmp/bottom
install -D -m 0644 "$generated/completion/btm.bash" "$share/bash-completion/completions/btm"
install -D -m 0644 "$generated/completion/_btm" "$share/zsh/vendor-completions/_btm"
install -D -m 0644 "$generated/completion/btm.fish" "$share/fish/vendor_completions.d/btm.fish"
install -D -m 0644 "$generated/manpage/btm.1" "$share/man/man1/btm.1"
gzip -9n "$share/man/man1/btm.1"
install -D -m 0644 desktop/bottom.desktop "$share/applications/bottom.desktop"
install -D -m 0644 assets/icons/bottom-system-monitor.svg \
  "$share/icons/hicolor/scalable/apps/bottom-system-monitor.svg"

docs=$share/doc/btm
install -D -m 0644 LICENSE "$docs/copyright"
"$scripts/rust-licenses.sh" bottom "$docs"

"$scripts/pack-deb.sh" "$root" "$here/control" "$package_version" "$out"
