#!/usr/bin/env bash
# Build the tree-sitter command-line tool from source and package it. Runs as root
# in a container of the target Debian release.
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
git fetch -q --depth 1 https://github.com/tree-sitter/tree-sitter "$commit"
git checkout -q FETCH_HEAD

# shellcheck source=scripts/rust-env.sh
. "$scripts/rust-env.sh"
cargo build --release --locked --package tree-sitter-cli

built=$(./target/release/tree-sitter --version)
if [[ $built != "tree-sitter $version "* ]]; then
  echo "error: expected tree-sitter $version, built $built" >&2
  exit 1
fi

root=$(mktemp -d)
chmod 0755 "$root"
install -D -m 0755 target/release/tree-sitter "$root/usr/bin/tree-sitter"
strip --strip-unneeded "$root/usr/bin/tree-sitter"

completions=$(mktemp -d)
for shell in bash zsh fish; do
  "$root/usr/bin/tree-sitter" complete --shell "$shell" >"$completions/$shell"
done
install -D -m 0644 "$completions/bash" "$root/usr/share/bash-completion/completions/tree-sitter"
install -D -m 0644 "$completions/zsh" "$root/usr/share/zsh/vendor-completions/_tree-sitter"
install -D -m 0644 "$completions/fish" "$root/usr/share/fish/vendor_completions.d/tree-sitter.fish"

docs=$root/usr/share/doc/tree-sitter-cli
install -D -m 0644 LICENSE "$docs/copyright"
install -D -m 0644 lib/src/unicode/LICENSE "$docs/third-party/unicode/LICENSE"
"$scripts/rust-licenses.sh" tree-sitter-cli "$docs" rquickjs-core wasmparser

"$scripts/pack-deb.sh" "$root" "$here/control" "$package_version" "$out"
