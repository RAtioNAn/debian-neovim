#!/usr/bin/env bash
# Run bottom's own tests on the source tree the package was built from. Runs as root in a
# container of the same Debian release.
#
# Usage: upstream-tests.sh SRC_DIR
#   SRC_DIR  source tree left by build-deb.sh, at the path it was built in
set -euo pipefail

src=$1
scripts=$(cd "$(dirname "$0")/../../scripts" && pwd)

export DEBIAN_FRONTEND=noninteractive
apt-get update -q

cd "$src"
# shellcheck source=scripts/rust-env.sh
. "$scripts/rust-env.sh"

# Like in neovim's tests, an ordinary user.
useradd --create-home tester
chown -R tester: "$src"

as_tester() {
  runuser -u tester -- env HOME=/home/tester "$@"
}

# Run every test even if one fails: the failed ones are listed at the end.
as_tester BTM_GENERATE=1 cargo test --release --locked --no-fail-fast
