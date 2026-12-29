#!/usr/bin/env bash
# Build Neovide from source and package it. Runs as root in a container of the target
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
apt-get install -qy --no-install-recommends ca-certificates curl git

src=${5:-$(mktemp -d)}
cd "$src"
git init -q
git fetch -q --depth 1 https://github.com/neovide/neovide "$commit"
git checkout -q FETCH_HEAD

# shellcheck source=scripts/rust-env.sh
. "$scripts/rust-env.sh"

root=$(mktemp -d)
chmod 0755 "$root"
share=$root/usr/share
docs=$share/doc/neovide
install -D -m 0644 LICENSE "$docs/copyright"
# Before the build, which unpacks all of Skia into the directory of skia-bindings.
"$scripts/rust-licenses.sh" neovide "$docs" gl skia-bindings skia-safe

# skia-bindings downloads Skia by a tag, which can be moved. Cargo.lock fixes the crate,
# the crate names the commit it was made from, and that one has the commit of Skia.
bindings=$(echo "$CARGO_HOME"/registry/src/*/skia-bindings-*)
bindings_commit=$(jq -r .git.sha1 "$bindings/.cargo_vcs_info.json")
rust_skia=$(mktemp -d)
git init -q "$rust_skia"
git -C "$rust_skia" fetch -q --depth 1 --filter blob:none \
  https://github.com/rust-skia/rust-skia "$bindings_commit"
skia_commit=$(git -C "$rust_skia" ls-tree FETCH_HEAD skia-bindings/skia |
  sed -nE 's/^160000 commit ([0-9a-f]{40})\t.*/\1/p')
sed -i "s/^skia = \".*\"$/skia = \"${skia_commit:?no commit of Skia}\"/" "$bindings/Cargo.toml"
if ! grep -qx "skia = \"$skia_commit\"" "$bindings/Cargo.toml"; then
  echo "error: skia-bindings no longer names the version of Skia in Cargo.toml" >&2
  exit 1
fi

# shellcheck source=packages/neovide/skia-env.sh
. "$here/skia-env.sh"
cargo build --release --locked

built=$(./target/release/neovide --version)
if [ "$built" != "neovide $version" ]; then
  echo "error: expected neovide $version, built $built" >&2
  exit 1
fi
install -D -m 0755 target/release/neovide "$root/usr/bin/neovide"

# Licenses of Skia and of the libraries that were compiled into it.
skia_build=$(find target/release/build -path '*/skia-bindings-*/out/skia/obj' -type d)
if [ ! -d "$skia_build" ]; then
  echo "error: Skia was not built from source" >&2
  exit 1
fi
skia=$bindings/skia
add_license() {
  local name=$1 dir=$2 files file
  files=$(cd "$dir" && find . -maxdepth 2 -type f \( -iname 'licen[sc]e*' \
    -o -iname 'copying*' -o -name FTL.TXT -o -name README.ijg \))
  [ -n "$files" ] || { echo "error: $name in Skia has no license file" >&2; exit 1; }
  while IFS= read -r file; do
    install -D -m 0644 "$dir/$file" "$docs/third-party/$name/$file"
  done <<<"$files"
}
sources=$docs/third-party/SOURCES
printf '\nSkia and the libraries compiled into it:\n' >>"$sources"
echo "skia https://github.com/rust-skia/skia/tree/$skia_commit" >>"$sources"
install -D -m 0644 "$skia/LICENSE" "$docs/third-party/skia/LICENSE"
add_license skcms "$skia/modules/skcms"
libraries=$(cd "$skia_build/third_party" && printf '%s\n' */*.ninja | cut -d/ -f1 | sort -u)
for name in $libraries; do
  [ "$name" != freetype2 ] || name=freetype
  add_license "$name" "$skia/third_party/externals/$name"
  url=$(sed -nE "s|^ *\"third_party/externals/$name\" *: *\"(.*)\",.*|\1|p" "$skia/DEPS")
  echo "$name ${url:?no source of $name}" >>"$sources"
done

# Fonts inside the program.
install -D -m 0644 assets/fonts/LICENSE "$docs/third-party/fonts/LICENSE"
# Names the authors of the icons.
install -D -m 0644 assets/README.md "$docs/third-party/icons/README.md"

install -D -m 0644 assets/neovide.desktop "$share/applications/neovide.desktop"
icons=$share/icons/hicolor
install -D -m 0644 assets/neovide.svg "$icons/scalable/apps/neovide.svg"
for size in 16x16 32x32 48x48 256x256; do
  install -D -m 0644 "assets/neovide-$size.png" "$icons/$size/apps/neovide.png"
done

"$scripts/pack-deb.sh" "$root" "$here/control" "$package_version" "$out"
