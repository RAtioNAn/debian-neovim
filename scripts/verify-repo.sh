#!/usr/bin/env bash
# Install neovim the way the README says. Runs as root in a debian:13 container.
#
# Usage: verify-repo.sh BASE_URL RELEASE    (RELEASE looks like 0.13.0-1)
set -euo pipefail

base_url=${1%/}
release=$2

export DEBIAN_FRONTEND=noninteractive
apt-get update -q
apt-get install -qy --no-install-recommends ca-certificates curl

# GitHub Pages may serve the previous version for a few minutes.
for _ in $(seq 1 40); do
  live=$(curl -fsS "$base_url/version.txt" || true)
  [ "$live" = "$release" ] && break
  sleep 15
done
if [ "$live" != "$release" ]; then
  echo "error: repository serves '$live', expected '$release'" >&2
  exit 1
fi

curl -fsSLo /etc/apt/keyrings/debian-neovim.gpg "$base_url/debian-neovim.gpg"
curl -fsSLo /etc/apt/sources.list.d/debian-neovim.sources "$base_url/debian-neovim.sources"
apt-get update -q --error-on=any
apt-get install -qy neovim

installed=$(dpkg-query -W -f '${Version}' neovim)
[ "$installed" = "$release~deb13" ] || {
  echo "error: installed $installed" >&2
  exit 1
}
nvim --version | head -n 1
