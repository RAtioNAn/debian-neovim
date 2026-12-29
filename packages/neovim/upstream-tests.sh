#!/usr/bin/env bash
# Run neovim's own test suites on a finished build. Runs as root in a container
# of the Debian release it was built for, with --network host: in Docker's own
# network localhost has no IPv6 address, and one test needs it.
#
# Usage: upstream-tests.sh SRC_DIR
#   SRC_DIR  source tree left by build-deb.sh, at the path it was built in
set -euo pipefail

src=$1
# shellcheck source=/dev/null
debian=$(. /etc/os-release && echo "$VERSION_ID")

# Full names of tests that fail for reasons outside the package.
skip=(
  # Expects a prerelease version of neovim.
  'remote-ssh connect() returns the local socket of the tunnel'
  # Expects SIGTERM to kill nvim before it installs its own handler, which takes
  # about 2 ms, so the result depends on the machine.
  'vim.system SystemObj:close() stops the process (SIGTERM, SIGKILL), also via Task:close()'
)
if [ "$debian" = 12 ]; then
  # Debian 12's git lists HEAD as one more branch.
  # shellcheck disable=SC2016
  skip+=(
    'vim.pack add() reports install/load errors after loading all input'
    'vim.pack update() confirmation buffer works'
    'vim.pack get() returns list with necessary data'
    'vim.pack get() reports potential revision after update'
    'vim.pack get() opts.offline can fetch new updates'
    'vim.pack get() works with `del()`'
    "vim.pack get() respects 'packlockfile'"
  )
  # Debian 12's ruby-neovim is 0.8.1, and rubyeval() needs 0.9.
  skip+=(
    'rubyeval() evaluates ruby objects'
    'rubyeval() returns nil for empty strings'
  )
fi
TEST_ARGS=
for name in "${skip[@]}"; do
  # The option takes a Lua pattern, so escape everything special. The quotes are
  # for cmake, which splits TEST_ARGS like a shell.
  # shellcheck disable=SC2001,SC2089
  TEST_ARGS+=" --filter-out \"$(sed 's/[^[:alnum:] ]/%&/g' <<<"$name")\""
done
# shellcheck disable=SC2090
export TEST_ARGS TEST_COLORS=0 TEST_TIMEOUT=600 TERM=xterm

export DEBIAN_FRONTEND=noninteractive
apt-get update -q
apt-get install -qy --no-install-recommends \
  acl attr build-essential ca-certificates cmake curl file gettext git less \
  ninja-build procps python3 tzdata unzip xdg-utils
# Without these the tests that use them are skipped. Debian has no PowerShell and no
# support of Neovim for Node.js and Perl, so the tests for those are still skipped.
apt-get install -qy --no-install-recommends \
  fish gdb inotify-tools locales-all lz4 man-db python3-pynvim ruby-neovim zip zstd
export LC_ALL=en_US.UTF-8

# Some tests expect an ordinary user, and one a user with two groups.
useradd --create-home --groups users tester
chown -R tester: "$src"
cd "$src"
as_tester() {
  runuser -u tester -- env HOME=/home/tester "$@"
}

as_tester cmake --build build --target unittest
as_tester make -C test/old/testdir NVIM_PRG="$src/build/bin/nvim"

# Run every group even if one fails, then list the failed tests.
status=0
as_tester cmake --build build --target functionaltest-parallel -j "$(nproc)" -- -k 0 || status=$?
as_tester cmake --build build --target functionaltest-summary
[ "$status" = 0 ] || echo "FAIL: neovim's functional tests, listed above" >&2
exit "$status"
