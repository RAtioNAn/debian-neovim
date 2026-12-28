#!/usr/bin/env bash
# Run Neovide's own tests on the source tree the package was built from. Runs as root in a
# container of the same Debian release.
#
# Usage: SITE=URL upstream-tests.sh SRC_DIR
#   SITE     address of the published repository, Neovim comes from there
#   SRC_DIR  source tree left by build-deb.sh, at the path it was built in
set -euo pipefail

src=$1
: "${SITE:?must be set}"
here=$(cd "$(dirname "$0")" && pwd)
scripts=$(cd "$here/../../scripts" && pwd)

export DEBIAN_FRONTEND=noninteractive
# Some tests start Neovim, and Debian's own is too old for them.
"$scripts/verify-repo.sh" "$SITE" neovim=0.12.0-1

cd "$src"
# shellcheck source=scripts/rust-env.sh
. "$scripts/rust-env.sh"
# shellcheck source=packages/neovide/skia-env.sh
. "$here/skia-env.sh"

# Like in neovim's tests, an ordinary user.
useradd --create-home tester
chown -R tester: "$src"

as_tester() {
  runuser -u tester -- env HOME=/home/tester "$@"
}

# Run every test even if one fails: the failed ones are listed at the end.
as_tester cargo test --release --locked --workspace --no-fail-fast
