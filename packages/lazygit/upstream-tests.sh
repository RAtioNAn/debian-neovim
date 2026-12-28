#!/usr/bin/env bash
# Run lazygit's own tests on the source tree the package was built from. Runs as root
# in a container of the same Debian release.
#
# Usage: upstream-tests.sh SRC_DIR
#   SRC_DIR  source tree left by build-deb.sh, at the path it was built in
set -euo pipefail

src=$1
here=$(cd "$(dirname "$0")" && pwd)

export DEBIAN_FRONTEND=noninteractive
apt-get update -q
apt-get install -qy --no-install-recommends ca-certificates git

cd "$src"
# shellcheck source=packages/lazygit/go-env.sh
. "$here/go-env.sh"

# Like in neovim's tests, an ordinary user.
useradd --create-home tester
chown -R tester: "$src"
timings=$(mktemp)
chown tester: "$timings"

as_tester() {
  runuser -u tester -- env HOME=/home/tester "$@"
}

# The same two steps as in lazygit's CI. Run the second even if the first fails: each
# lists its failed tests.
status=0
as_tester go test ./... -short || status=1
# These drive the whole program in a terminal, in real git repositories.
as_tester LAZYGIT_TEST_TIMING="$timings" \
  go test -count=1 -timeout 15m pkg/integration/clients/*.go || status=1

count=$(wc -l <"$timings")
echo "$count integration tests ran"
[ "$count" -gt 0 ] || status=1
exit "$status"
