#!/usr/bin/env bash
# Install neovim the way the README says. Runs as root in a Debian container.
#
# Usage: verify-repo.sh BASE_URL RELEASE    (RELEASE looks like 0.13.0-1)
set -euo pipefail

base_url=${1%/}
release=$2
# shellcheck source=/dev/null
. /etc/os-release
expected=$release~deb$VERSION_ID

export DEBIAN_FRONTEND=noninteractive
apt-get update -q
apt-get install -qy --no-install-recommends ca-certificates curl

# Every step is chained: "set -e" does not apply inside a condition.
fetch() {
  curl -fsSLo /etc/apt/keyrings/debian-neovim.gpg "$base_url/debian-neovim.gpg" &&
    curl -fsSLo /etc/apt/sources.list.d/debian-neovim.sources "$base_url/$VERSION_CODENAME.sources" &&
    apt-get update -q --error-on=any || return
  candidate=$(apt-cache policy neovim | awk '$1 == "Candidate:" { print $2 }')
  if [ "$candidate" != "$expected" ]; then
    echo "error: repository offers '$candidate', expected '$expected'"
    return 1
  fi
  apt-get install -qy --download-only neovim
}

# GitHub Pages caches each file for ten minutes on its own, so after a deploy
# the signed index, the package lists and the packages can be out of step.
timeout=900
log=$(mktemp)
until fetch >"$log" 2>&1; do
  if [ "$SECONDS" -ge "$timeout" ]; then
    cat "$log" >&2
    echo "error: repository is not consistent after $timeout seconds" >&2
    exit 1
  fi
  echo "not ready after $SECONDS seconds: $(grep -m 1 -iE '^(E|error|curl):' "$log" || true)"
  sleep 15
done
cat "$log"

apt-get install -qy neovim

installed=$(dpkg-query -W -f '${Version}' neovim)
[ "$installed" = "$expected" ] || {
  echo "error: installed $installed" >&2
  exit 1
}
nvim --version | head -n 1
