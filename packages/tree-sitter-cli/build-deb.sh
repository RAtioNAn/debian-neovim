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

# Libraries without a license file in their source package, checked by hand. The
# package names their license and the address of their source instead.
no_license_file=" rquickjs-core wasmparser "

# Debian updates rustc-web for its browsers, so it is much newer than rustc.
export DEBIAN_FRONTEND=noninteractive
apt-get update -q
apt-get install -qy --no-install-recommends \
  build-essential ca-certificates cargo-web git jq rustc-web

src=${5:-$(mktemp -d)}
cd "$src"
git init -q
git fetch -q --depth 1 https://github.com/tree-sitter/tree-sitter "$commit"
git checkout -q FETCH_HEAD

# shellcheck source=packages/tree-sitter-cli/build-env.sh
. "$here/build-env.sh"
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

# The Rust libraries are linked statically, so ship their licenses as well.
docs=$root/usr/share/doc/tree-sitter-cli
install -D -m 0644 LICENSE "$docs/copyright"
install -D -m 0644 lib/src/unicode/LICENSE "$docs/third-party/unicode/LICENSE"
target=$(rustc -vV | sed -n 's/^host: //p')
metadata=$(mktemp)
cargo metadata --locked --format-version 1 --filter-platform "$target" >"$metadata"
linked=$(cargo tree --locked --package tree-sitter-cli --edges normal,no-proc-macro \
  --target "$target" --prefix none --format '{p}' | cut -d' ' -f1,2 | sort -u)
while read -r name crate_version; do
  # Empty for the parts of tree-sitter itself.
  crate=$(jq -r --arg name "$name" --arg version "${crate_version#v}" '.packages[]
    | select(.name == $name and .version == $version and .source != null)
    | [.manifest_path, .license, .repository] | @tsv' "$metadata")
  [ -n "$crate" ] || continue
  IFS=$'\t' read -r manifest license repository <<<"$crate"
  dir=$(dirname "$manifest")
  found=$(cd "$dir" && find . -type f \( -iname 'licen[sc]e*' -o -iname 'copying*' \
    -o -iname 'copyright*' -o -iname 'unlicense*' -o -iname 'notice*' \))
  if [ -n "$found" ]; then
    while IFS= read -r file; do
      install -D -m 0644 "$dir/$file" "$docs/third-party/$name/$file"
    done <<<"$found"
  elif [[ $no_license_file == *" $name "* ]]; then
    mkdir -p "$docs/third-party/$name"
    printf 'License: %s\nSource: %s\n' "$license" "$repository" >"$docs/third-party/$name/LICENSE"
  else
    echo "error: $name ($license, $repository) has no license file" >&2
    exit 1
  fi
done <<<"$linked"

# dpkg's tools expect a debian directory.
work=$(mktemp -d)
mkdir "$work/debian" "$root/DEBIAN"
cat "$here/control" >"$work/debian/control"
cat >"$work/debian/changelog" <<CHANGELOG
tree-sitter-cli ($package_version) stable; urgency=medium

  * tree-sitter $version.

 -- $MAINTAINER  $(date -R)
CHANGELOG
sed -i "1a Maintainer: $MAINTAINER" "$work/debian/control"
(
  cd "$work"
  dpkg-shlibdeps "$root/usr/bin/tree-sitter"
  dpkg-gencontrol -P"$root"
)
(cd "$root" && find usr -type f -print0 | sort -z | xargs -0 md5sum >DEBIAN/md5sums)
dpkg-deb --root-owner-group --build "$root" "$out"
ls -l "$out"
