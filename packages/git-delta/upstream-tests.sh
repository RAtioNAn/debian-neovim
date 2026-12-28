#!/usr/bin/env bash
# Run delta's own tests on the source tree the package was built from. Runs as root in a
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

# The same steps as in delta's CI. Run all of them even if one fails: each lists its
# failed tests.
status=0
as_tester cargo test --release --locked --no-fail-fast || status=1
# These run the program on the source tree's own git history. Without a history the
# first one would compare nothing with nothing.
[ "$(as_tester git log --patch | wc -l)" -gt 1000 ] || status=1
as_tester bash -o pipefail tests/test_raw_output_matches_git_on_full_repo_history || status=1
as_tester bash -e -o pipefail tests/test_deprecated_options >/dev/null || status=1
exit "$status"
