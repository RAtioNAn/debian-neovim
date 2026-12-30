#!/usr/bin/env bash
# Build a signed static apt repository. Runs as root in a debian:13 container.
#
# Usage: build-repo.sh DEB_DIR OUT_DIR BASE_URL
#   SIGNING_KEY              armored private key
#   SIGNING_KEY_FINGERPRINT  the key users already trust; any other is refused
#
# Packages go to the Debian release named by their version suffix (~deb13).
set -euo pipefail

debs=$(realpath "$1")
mkdir -p "$2"
out=$(realpath "$2")
base_url=${3%/}
web=$(cd "$(dirname "$0")/../web" && pwd)
: "${SIGNING_KEY:?must be set}" "${SIGNING_KEY_FINGERPRINT:?must be set}"
name="debian-neovim"
architectures="amd64 arm64"
declare -A codenames=([13]=trixie [12]=bookworm)

export DEBIAN_FRONTEND=noninteractive
apt-get update -q
apt-get install -qy --no-install-recommends apt-utils gnupg

GNUPGHOME=$(mktemp -d)
export GNUPGHOME
trap 'gpgconf --kill all; rm -rf "$GNUPGHOME"' EXIT
gpg --batch --quiet --import <<<"$SIGNING_KEY"
unset SIGNING_KEY
fingerprint=$(gpg --batch --with-colons --list-keys | awk -F: '$1 == "fpr" { print $10 }')
if [ "$fingerprint" != "$SIGNING_KEY_FINGERPRINT" ]; then
  echo "error: signing key is '$fingerprint', expected '$SIGNING_KEY_FINGERPRINT'" >&2
  exit 1
fi

# Name files after the package fields: GitHub replaces "~" in asset names.
# The newest version of each package, by "debian package".
declare -A newest=()
while IFS= read -r deb; do
  package=$(dpkg-deb -f "$deb" Package)
  version=$(dpkg-deb -f "$deb" Version)
  debian=${version##*~deb}
  codename=${codenames[$debian]:-}
  if [ -z "$codename" ]; then
    echo "error: $version is not for a known Debian release" >&2
    exit 1
  fi
  mkdir -p "$out/pool/$codename"
  cp "$deb" "$out/pool/$codename/${package}_${version}_$(dpkg-deb -f "$deb" Architecture).deb"
  key="$debian $package"
  if [ -z "${newest[$key]:-}" ] || dpkg --compare-versions "$version" gt "${newest[$key]}"; then
    newest[$key]=$version
  fi
done < <(find "$debs" -type f -name '*.deb')
if [ "${#newest[@]}" -eq 0 ]; then
  echo "error: no packages in $debs" >&2
  exit 1
fi

cd "$out"
versions=
while read -r debian package; do
  codename=${codenames[$debian]}
  version=${newest["$debian $package"]}
  for arch in $architectures; do
    file=pool/$codename/${package}_$version
    if [ ! -f "${file}_$arch.deb" ] && [ ! -f "${file}_all.deb" ]; then
      echo "error: $package $version has no $arch package" >&2
      exit 1
    fi
  done
  echo "${version%~deb*}" >"$codename.$package.version"
  if [ "$package" = neovim ]; then
    versions="$versions${versions:+ · }Debian $debian: ${version%-*}"
  fi
done < <(printf '%s\n' "${!newest[@]}" | sort -rn)

for pool in pool/*; do
  codename=${pool#pool/}
  dist=dists/$codename

  for arch in $architectures; do
    dir=$dist/main/binary-$arch
    # by-hash keeps clients consistent while the CDN still caches older indexes.
    mkdir -p "$dir/by-hash/SHA256"
    apt-ftparchive --arch "$arch" packages "$pool" >"$dir/Packages"
    gzip -9nk "$dir/Packages"
    for index in "$dir/Packages" "$dir/Packages.gz"; do
      cp "$index" "$dir/by-hash/SHA256/$(sha256sum "$index" | cut -d' ' -f1)"
    done
  done

  # Only SHA256, like the by-hash copies: apt asks for the strongest hash listed here.
  release=$(mktemp)
  apt-ftparchive \
    -o APT::FTPArchive::Release::MD5=false \
    -o APT::FTPArchive::Release::SHA1=false \
    -o APT::FTPArchive::Release::SHA512=false \
    -o APT::FTPArchive::Release::Origin="$name" \
    -o APT::FTPArchive::Release::Label="$name" \
    -o APT::FTPArchive::Release::Suite="$codename" \
    -o APT::FTPArchive::Release::Codename="$codename" \
    -o APT::FTPArchive::Release::Architectures="$architectures" \
    -o APT::FTPArchive::Release::Components=main \
    -o APT::FTPArchive::Release::Acquire-By-Hash=yes \
    release "$dist" >"$release"
  cp "$release" "$dist/Release"
  gpg --batch --yes --armor --detach-sign --output "$dist/Release.gpg" "$dist/Release"
  gpg --batch --yes --clearsign --output "$dist/InRelease" "$dist/Release"

  # With i386 enabled, for Steam or Wine, every "apt update" would say that this
  # repository does not have it.
  cat >"$codename.sources" <<SOURCES
Types: deb
URIs: $base_url
Suites: $codename
Components: main
Architectures-Remove: i386
Signed-By: /etc/apt/keyrings/$name.gpg
SOURCES
done

# The first instructions for Debian 13 used this name.
if [ -f trixie.sources ]; then
  cp trixie.sources "$name.sources"
fi

gpg --batch --export --output "$name.gpg"
sed -e "s|@VERSIONS@|$versions|g" \
  -e "s|@BASE_URL@|$base_url|g" \
  -e "s|@FINGERPRINT@|$(sed 's/..../& /g; s/ $//' <<<"$fingerprint")|g" \
  "$web/index.html" >index.html
# Google Search Console drops the site when this file is gone.
cp "$web/google4fc461ecab7b6a6d.html" .
chmod -R a+rX "$out"
