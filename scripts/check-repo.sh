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
for dist in "$site"/dists/*; do
  codename=$(basename "$dist")

  # apt takes the strongest hash that Release has and asks for the index under that name.
  # When it is not there, apt silently reads the ordinary copy, which can be outdated.
  hashes=$(grep -E '^[^ ]+:$' "$dist/Release" | xargs)
  if [ "$hashes" != SHA256: ]; then
    echo "error: $codename has by-hash copies for SHA256, but Release lists '$hashes'" >&2
    exit 1
  fi

  # apt reads only one copy of each index, so compare all of them, by-hash too.
  (
    cd "$dist"
    awk '/^[^ ]/ { hashes = $1 == "SHA256:"; next }
      hashes {
        print $1 "  " $3
        sub("[^/]*$", "by-hash/SHA256/" $1, $3)
        print $1 "  " $3
      }' Release | sha256sum --check --strict --quiet
  )

  # A file can have two descriptions. dpkg-deb, which gave the file its name, and
  # apt-ftparchive, which wrote the index, can then see different packages in it.
  awk -v RS= -F '\n' '{
    split("", value)
    for (i = 1; i <= NF; i++) if (match($i, /^[A-Za-z]+: /)) {
      value[substr($i, 1, RLENGTH - 2)] = substr($i, RLENGTH + 1)
    }
    name = value["Package"] "_" value["Version"] "_" value["Architecture"] ".deb"
    file = value["Filename"]
    sub(".*/", "", file)
    if (file != name) {
      print "error: the index has " name " in the file " file >"/dev/stderr"
      exit 1
    }
  }' "$dist"/main/binary-*/Packages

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
    for file in "$site/$codename".*.version; do
      package=$(basename "$file" .version)
      package=${package#"$codename."}
      release=$(<"$file")
      candidate=$(apt-cache policy "$package" | awk '$1 == "Candidate:" { print $2 }')
      if [ "${candidate%~deb*}" != "$release" ]; then
        echo "error: $codename $arch offers $package '$candidate', expected '$release'" >&2
        exit 1
      fi
      (cd "$dir" && apt-get download -q "$package=$candidate")
      echo "ok: $codename $arch $package $candidate"
      checked=$((checked + 1))
    done
  done
done

if [ "$checked" -eq 0 ]; then
  echo "error: no packages in $site" >&2
  exit 1
fi
