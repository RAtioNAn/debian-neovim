#!/usr/bin/env bash
# Run tree-sitter's own test suite on the source tree the package was built from.
# Runs as root in a container of the same Debian release.
#
# Usage: upstream-tests.sh SRC_DIR
#   SRC_DIR  source tree left by build-deb.sh, at the path it was built in
set -euo pipefail

src=$1
scripts=$(cd "$(dirname "$0")/../../scripts" && pwd)

export DEBIAN_FRONTEND=noninteractive
apt-get update -q
apt-get install -qy --no-install-recommends nodejs

cd "$src"
# shellcheck source=scripts/rust-env.sh
. "$scripts/rust-env.sh"

# Like in neovim's tests, an ordinary user.
useradd --create-home tester
chown -R tester: "$src"

# Many test grammars are ES modules. Debian 12's Node.js 18 takes a .js file for
# CommonJS unless a package.json says otherwise. Some tests write their grammar to
# the temporary directory.
TMPDIR=$(mktemp -d)
export TMPDIR
echo '{"type": "module"}' >"$TMPDIR/package.json"
grep -lE '^export ' test/fixtures/test_grammars/*/grammar.js | while IFS= read -r grammar; do
  cp "$TMPDIR/package.json" "$(dirname "$grammar")/"
done
chown -R tester: "$TMPDIR" test

as_tester() {
  runuser -u tester -- env HOME=/home/tester "$@"
}

as_tester cargo run --release --locked --package xtask -- fetch-fixtures
as_tester cargo run --release --locked --package xtask -- generate-fixtures
# Run every test even if one fails: the failed ones are listed at the end.
as_tester cargo test --release --locked --workspace --no-fail-fast
