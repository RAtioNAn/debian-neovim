#!/usr/bin/env bash
# Check a built apt repository the way a client would, before it goes live.
# Runs as root in a Debian container.
#
# Usage: check-repo.sh SITE_DIR
set -euo pipefail

site=$(realpath "$1")
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

checked=0
for file in "$site"/*.version; do
  [ -e "$file" ] || continue
  codename=$(basename "$file" .version)
  release=$(<"$file")

  # apt reads only one copy of each index, so compare all of them, by-hash too.
  (
    cd "$site/dists/$codename"
    awk '/^[^ ]/ { hashes = $1 == "SHA256:"; next }
      hashes {
        print $1 "  " $3
        sub("[^/]*$", "by-hash/SHA256/" $1, $3)
        print $1 "  " $3
      }' Release | sha256sum --check --strict --quiet
  )

  for arch in amd64 arm64; do
    dir=$work/$codename-$arch
    mkdir -p "$dir/sources" "$dir/lists/partial" "$dir/cache/archives/partial"
    touch "$dir/status"
    sed -e "s|^URIs:.*|URIs: file:$site|" \
      -e "s|^Signed-By:.*|Signed-By: $site/debian-neovim.gpg|" \
      "$site/$codename.sources" >"$dir/sources/debian-neovim.sources"
    cat >"$dir/apt.conf" <<CONF
Dir::Etc::SourceList "/dev/null";
Dir::Etc::SourceParts "$dir/sources";
Dir::State::Lists "$dir/lists";
Dir::State::Status "$dir/status";
Dir::Cache "$dir/cache";
APT::Architecture "$arch";
APT::Architectures { "$arch"; };
APT::Sandbox::User "root";
CONF
    export APT_CONFIG=$dir/apt.conf

    apt-get update -q --error-on=any
    candidate=$(apt-cache policy neovim | awk '$1 == "Candidate:" { print $2 }')
    if [ "${candidate%~deb*}" != "$release" ]; then
      echo "error: $codename $arch offers '$candidate', expected '$release'" >&2
      exit 1
    fi
    (cd "$dir" && apt-get download -q "neovim=$candidate")
    echo "ok: $codename $arch $candidate"
    checked=$((checked + 1))
  done
done

if [ "$checked" -eq 0 ]; then
  echo "error: no Debian release in $site" >&2
  exit 1
fi
