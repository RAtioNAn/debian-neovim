#!/usr/bin/env bash
# Install the packages the way the README says. Runs as root in a Debian container.
#
# Usage: verify-repo.sh BASE_URL PACKAGE=RELEASE...    (neovim=0.13.0-1)
set -euo pipefail

base_url=${1%/}
shift
# shellcheck source=/dev/null
. /etc/os-release
packages=("${@%%=*}")
[ "${#packages[@]}" -gt 0 ] || { echo "error: no packages given" >&2; exit 1; }

export DEBIAN_FRONTEND=noninteractive
apt-get update -q
apt-get install -qy --no-install-recommends ca-certificates curl

# Every step is chained: "set -e" does not apply inside a condition.
fetch() {
  local package release expected candidate
  curl -fsSLo /etc/apt/keyrings/debian-neovim.gpg "$base_url/debian-neovim.gpg" &&
    chmod a+r /etc/apt/keyrings/debian-neovim.gpg &&
    curl -fsSLo /etc/apt/sources.list.d/debian-neovim.sources "$base_url/$VERSION_CODENAME.sources" &&
    apt-get update -q --error-on=any || return
  for release in "$@"; do
    package=${release%%=*}
    expected=${release#*=}~deb$VERSION_ID
    candidate=$(apt-cache policy "$package" | awk '$1 == "Candidate:" { print $2 }')
    # A newer version is fine: another deploy may have finished in the meantime.
    if [[ $candidate != *"~deb$VERSION_ID" ]] || dpkg --compare-versions "$candidate" lt "$expected"; then
      echo "error: repository offers $package '$candidate', expected '$expected'"
      return 1
    fi
  done
  apt-get install -qy --download-only "${packages[@]}"
}

# GitHub Pages caches each file for ten minutes on its own, so after a deploy
# the signed index, the package lists and the packages can be out of step.
timeout=900
log=$(mktemp)
until fetch "$@" >"$log" 2>&1; do
  if [ "$SECONDS" -ge "$timeout" ]; then
    cat "$log" >&2
    echo "error: repository is not consistent after $timeout seconds" >&2
    exit 1
  fi
  echo "not ready after $SECONDS seconds: $(grep -m 1 -iE '^(E|error|curl):' "$log" || true)"
  sleep 15
done
cat "$log"

apt-get install -qy "${packages[@]}"

for package in "${packages[@]}"; do
  installed=$(dpkg-query -W -f '${Version}' "$package")
  [[ $installed == *"~deb$VERSION_ID" ]] || {
    echo "error: installed $package $installed" >&2
    exit 1
  }
  echo "installed $package $installed"
  # A font has no commands.
  dpkg -L "$package" | { grep '^/usr/bin/.' || true; } | while IFS= read -r command; do
    "$command" --version | head -n 1
  done
done
