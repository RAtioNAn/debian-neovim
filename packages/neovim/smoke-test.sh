#!/usr/bin/env bash
# Smoke test a package in a fresh container of its Debian release, one per mode.
#
# Usage: smoke-test.sh clean|upgrade VERSION DEB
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

# Debian's own package brings these, so replacing it must not make them unneeded.
apt-get autoremove -qy
for name in python3-pynvim xclip xxd; do
  got=$(dpkg-query -W -f '${db:Status-Status}' "$name" 2>/dev/null || true)
  [ "$got" = installed ] || fail "$name is not installed together with neovim"
done
got=$(nvim --headless -u NONE '+python3 print(6 * 7)' +quit 2>&1 || true)
[ "$got" = 42 ] || fail "Python plugins do not work: $got"

# Debian 12 registers these, but this package has no such commands.
for name in rvim rview; do
  case "$(readlink "/etc/alternatives/$name" || true)" in
    *neovim*) fail "$name points to a file of the replaced package" ;;
  esac
done

# A manual install leaves this directory behind. nvim must not look for its parsers there.
mkdir -p /usr/local/lib/nvim

lua=$(mktemp --suffix=.lua)
cat >"$lua" <<'LUA'
local tree = vim.treesitter.get_string_parser('local x = 1', 'lua'):parse()[1]
assert(tree:root():type() == 'chunk')
assert(not tree:root():has_error())
assert(jit, 'built without LuaJIT')
assert(vim.fn.filereadable(vim.env.VIMRUNTIME .. '/doc/help.txt') == 1)

local parsers = vim.api.nvim_get_runtime_file('parser/*.so', true)
assert(#parsers > 0, 'no treesitter parsers')
for _, parser in ipairs(parsers) do
  vim.treesitter.get_string_parser('x\n', vim.fn.fnamemodify(parser, ':t:r')):parse()
end
print(#parsers .. ' treesitter parsers work')

local file = vim.fn.tempname()
vim.cmd.edit(file)
vim.cmd('normal! ihello')
vim.cmd('silent write')
assert(vim.fn.readfile(file)[1] == 'hello', 'the edited file was not saved')
LUA
nvim --headless -u NONE -l "$lua" || fail "Lua, treesitter or editing does not work"

docs=/usr/share/doc/neovim
[ -s $docs/copyright ] || fail "license is missing"
for name in cjson klib libuv lpeg luajit mpack nvim nvim/vterm treesitter \
  treesitter/unicode treesitter_c xdiff; do
  [ -n "$(find "$docs/third-party/$name" -maxdepth 1 -type f -size +0 2>/dev/null)" ] ||
    fail "license of $name is missing"
done
# These are cut out of the source code, so check that the text is there.
grep -q 'Permission is hereby granted' $docs/third-party/cjson/NOTICES ||
  fail "license of cjson is incomplete"
grep -q 'Redistributions in binary form' $docs/third-party/nvim/NOTICES ||
  fail "licenses from neovim's source code are incomplete"

apt-get install -qy --no-install-recommends bash-completion binutils locales zsh

# Debian's own package is translated, so replacing it must not lose that.
localedef -i ru_RU -f UTF-8 ru_RU.UTF-8
got=$(LC_ALL=ru_RU.UTF-8 nvim --headless -u NONE +nosuchcommand +quit 2>&1 || true)
case "$got" in
  *"Not an editor command"*) fail "messages are not translated" ;;
  *E492*) ;;
  *) fail "unexpected message: $got" ;;
esac

got=$(bash -c '. /usr/share/bash-completion/bash_completion
  _completion_loader nvim; complete -p nvim' 2>&1 || true)
[[ $got == *_nvim* ]] || fail "bash completion does not work: $got"
# shellcheck disable=SC2016
got=$(zsh -fc 'autoload -Uz compinit; compinit -D -u; echo $_comps[nvim]')
[ "$got" = _nvim ] || fail "zsh completion does not work: $got"

for file in /usr/bin/nvim /usr/lib/nvim/parser/lua.so; do
  got=$(readelf -dW "$file")
  [[ $got == *BIND_NOW* ]] || fail "$file is built without full RELRO"
done
got=$(readelf --dyn-syms -W /usr/bin/nvim)
[[ $got == *__memcpy_chk* ]] || fail "nvim is built without _FORTIFY_SOURCE"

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
