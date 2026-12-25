#!/usr/bin/env bash
# Test a package in a fresh container of its Debian release, one per mode.
#
# Usage: test-deb.sh clean|upgrade VERSION DEB
#   clean    install on a system without neovim
#   upgrade  install over Debian's own neovim and neovim-runtime
set -euo pipefail

mode=$1
version=$2
deb=$(realpath "$3")

fail() {
  echo "FAIL: $*" >&2
  exit 1
}

export DEBIAN_FRONTEND=noninteractive
apt-get update -q
case "$mode" in
  clean) ;;
  upgrade) apt-get install -qy neovim ;;
  *) fail "unknown mode $mode" ;;
esac

apt-get install -qy "$deb"

[ "$(command -v nvim)" = /usr/bin/nvim ] || fail "nvim is not in /usr/bin"
got=$(nvim --version | head -n 1)
[ "$got" = "NVIM v$version" ] || fail "expected NVIM v$version, got $got"
runtime=$(dpkg-query -W -f '${db:Status-Status}' neovim-runtime 2>/dev/null || true)
[ "$runtime" != installed ] || fail "neovim-runtime from Debian is still installed"

# Debian 12 registers these, but this package has no such commands.
for name in rvim rview; do
  case "$(readlink "/etc/alternatives/$name" || true)" in
    *neovim*) fail "$name points to a file of the replaced package" ;;
  esac
done

lua=$(mktemp --suffix=.lua)
cat >"$lua" <<'LUA'
local tree = vim.treesitter.get_string_parser('local x = 1', 'lua'):parse()[1]
assert(tree:root():type() == 'chunk')
assert(not tree:root():has_error())
assert(jit, 'built without LuaJIT')
assert(vim.fn.filereadable(vim.env.VIMRUNTIME .. '/doc/help.txt') == 1)
LUA
nvim --headless -u NONE -l "$lua" || fail "Lua or treesitter does not work"

[ -s /usr/share/doc/neovim/copyright ] || fail "license is missing"
[ -d /usr/share/doc/neovim/third-party/luajit ] || fail "third-party licenses are missing"

for name in editor vi vim ex view vimdiff; do
  got=$("$name" --version | head -n 1)
  [ "$got" = "NVIM v$version" ] || fail "$name does not run nvim"
done
view --headless -u NONE '+if !&readonly | cquit | endif' +quit "$lua" ||
  fail "view does not open files read-only"

apt-get remove -qy neovim
for name in editor vi vim ex view vimdiff; do
  case "$(readlink "/etc/alternatives/$name" || true)" in
    *nvim* | *neovim*) fail "$name still points to the removed neovim" ;;
  esac
done
[ ! -e /usr/share/nvim/runtime ] || fail "runtime files are left behind"

echo "PASS: $mode"
