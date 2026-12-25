#!/usr/bin/env bash
# Build a signed static apt repository. Runs as root in a debian:13 container.
#
# Usage: SIGNING_KEY="<armored private key>" build-repo.sh DEB_DIR OUT_DIR BASE_URL
set -euo pipefail

debs=$(realpath "$1")
mkdir -p "$2"
out=$(realpath "$2")
base_url=${3%/}
web=$(cd "$(dirname "$0")/../web" && pwd)
: "${SIGNING_KEY:?must be set}"
name=debian-neovim
architectures="amd64 arm64"

export DEBIAN_FRONTEND=noninteractive
apt-get update -q
apt-get install -qy --no-install-recommends apt-utils gnupg

GNUPGHOME=$(mktemp -d)
export GNUPGHOME
trap 'gpgconf --kill all; rm -rf "$GNUPGHOME"' EXIT
gpg --batch --quiet --import <<<"$SIGNING_KEY"
unset SIGNING_KEY

# Name files after the package fields: GitHub replaces "~" in asset names.
pool=$out/pool/main/n/neovim
mkdir -p "$pool"
newest=
while IFS= read -r deb; do
  version=$(dpkg-deb -f "$deb" Version)
  cp "$deb" "$pool/neovim_${version}_$(dpkg-deb -f "$deb" Architecture).deb"
  if [ -z "$newest" ] || dpkg --compare-versions "$version" gt "$newest"; then
    newest=$version
  fi
done < <(find "$debs" -type f -name '*.deb')
if [ -z "$newest" ]; then
  echo "error: no packages in $debs" >&2
  exit 1
fi
for arch in $architectures; do
  if [ ! -f "$pool/neovim_${newest}_$arch.deb" ]; then
    echo "error: $newest has no $arch package" >&2
    exit 1
  fi
done

cd "$out"
dist=dists/trixie
for arch in $architectures; do
  dir=$dist/main/binary-$arch
  # by-hash keeps clients consistent while the CDN still caches older indexes.
  mkdir -p "$dir/by-hash/SHA256"
  apt-ftparchive --arch "$arch" packages pool >"$dir/Packages"
  gzip -9nk "$dir/Packages"
  for index in "$dir/Packages" "$dir/Packages.gz"; do
    cp "$index" "$dir/by-hash/SHA256/$(sha256sum "$index" | cut -d' ' -f1)"
  done
done

release=$(mktemp)
apt-ftparchive \
  -o APT::FTPArchive::Release::Origin="$name" \
  -o APT::FTPArchive::Release::Label="$name" \
  -o APT::FTPArchive::Release::Suite=trixie \
  -o APT::FTPArchive::Release::Codename=trixie \
  -o APT::FTPArchive::Release::Architectures="$architectures" \
  -o APT::FTPArchive::Release::Components=main \
  -o APT::FTPArchive::Release::Acquire-By-Hash=yes \
  release "$dist" >"$release"
cp "$release" "$dist/Release"
gpg --batch --yes --armor --detach-sign --output "$dist/Release.gpg" "$dist/Release"
gpg --batch --yes --clearsign --output "$dist/InRelease" "$dist/Release"

gpg --batch --export --output "$name.gpg"
cat >"$name.sources" <<SOURCES
Types: deb
URIs: $base_url
Suites: trixie
Components: main
Signed-By: /etc/apt/keyrings/$name.gpg
SOURCES
echo "${newest%~deb13}" >version.txt

fingerprint=$(gpg --batch --with-colons --list-keys | awk -F: '$1 == "fpr" { print $10; exit }')
sed -e "s|@VERSION@|${newest%-*}|g" \
  -e "s|@BASE_URL@|$base_url|g" \
  -e "s|@FINGERPRINT@|$(sed 's/..../& /g; s/ $//' <<<"$fingerprint")|g" \
  "$web/index.html" >index.html
chmod -R a+rX "$out"
