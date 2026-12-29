#!/usr/bin/env bash
# Build delta from source and package it. Runs as root in a container of the target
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
git fetch -q --depth 1 https://github.com/dandavison/delta "$commit"
git checkout -q FETCH_HEAD

# shellcheck source=scripts/rust-env.sh
. "$scripts/rust-env.sh"
cargo build --release --locked

built=$(./target/release/delta --version)
if [ "$built" != "delta $version" ]; then
  echo "error: expected delta $version, built $built" >&2
  exit 1
fi

root=$(mktemp -d)
chmod 0755 "$root"
share=$root/usr/share
install -D -m 0755 target/release/delta "$root/usr/bin/delta"
strip --strip-unneeded "$root/usr/bin/delta"

completions=$(mktemp -d)
for shell in bash zsh fish; do
  "$root/usr/bin/delta" --generate-completion "$shell" >"$completions/$shell"
done
install -D -m 0644 "$completions/bash" "$share/bash-completion/completions/delta"
install -D -m 0644 "$completions/zsh" "$share/zsh/vendor-completions/_delta"
install -D -m 0644 "$completions/fish" "$share/fish/vendor_completions.d/delta.fish"

# The same two paths as in Debian: users include the themes from there.
install -D -m 0644 themes.gitconfig "$root/etc/delta/themes.gitconfig"
mkdir -p "$share/delta"
ln -s /etc/delta/themes.gitconfig "$share/delta/themes.gitconfig"

docs=$share/doc/git-delta
install -D -m 0644 LICENSE "$docs/copyright"
"$scripts/rust-licenses.sh" git-delta "$docs" delta-mdcat smashquote
# The syntaxes and themes in delta come from bat, which has their licenses in a compressed
# file. The first 8 bytes of the content are its length.
perl -MCompress::Zlib -0777 -ne 'print substr(uncompress($_) // die("not compressed\n"), 8)' \
  "$CARGO_HOME"/registry/src/*/bat-[0-9]*/assets/acknowledgements.bin \
  >"$docs/third-party/bat/ACKNOWLEDGEMENTS"

"$scripts/pack-deb.sh" "$root" "$here/control" "$package_version" "$out"
