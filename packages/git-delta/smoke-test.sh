#!/usr/bin/env bash
# Smoke test a package in a fresh container of its Debian release, one per mode.
#
# Usage: smoke-test.sh clean|upgrade VERSION DEB
#   clean    install on a system without git-delta
#   upgrade  install over Debian's own git-delta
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
  upgrade)
    if ! apt-cache show git-delta >/dev/null 2>&1; then
      echo "PASS: $mode, this Debian release has no git-delta"
      exit 0
    fi
    apt-get install -qy git-delta
    # A user's own change in a configuration file has to survive.
    echo "# changed by the user" >>/etc/delta/themes.gitconfig
    ;;
  *) fail "unknown mode $mode" ;;
esac

# Keeping one's own file is also the default answer when dpkg asks.
apt-get install -qy -o Dpkg::Options::=--force-confold "$deb"

[ "$(command -v delta)" = /usr/bin/delta ] || fail "delta is not in /usr/bin"
[ -x /usr/bin/git ] || fail "git was not installed with the package"
[ -x /usr/bin/less ] || fail "less was not installed with the package"
got=$(delta --version)
[ "$got" = "delta $version" ] || fail "expected delta $version, got $got"

docs=/usr/share/doc/git-delta
[ -s $docs/copyright ] || fail "license is missing"
grep -q . $docs/third-party/libgit2-sys/*/libgit2/COPYING || fail "libgit2's license is missing"
for part in syntaxes themes; do
  grep -q "^## $part/.*LICENSE" $docs/third-party/bat/ACKNOWLEDGEMENTS ||
    fail "licenses of the $part are missing"
done
grep -q '^rust [0-9.]* (.*) https://' $docs/third-party/SOURCES && [ -d $docs/third-party/rust ] ||
  fail "license of Rust's standard library is missing"
grep -q '^ansi_colours [0-9.]* (LGPL.*) https://' $docs/third-party/SOURCES ||
  fail "list of libraries is missing"
if [ "$mode" = upgrade ]; then
  got=$(tail -n 1 /etc/delta/themes.gitconfig)
  [ "$got" = "# changed by the user" ] || fail "the user's configuration file is overwritten"
else
  dpkg --verify git-delta || fail "installed files differ from the package"
fi

apt-get install -qy --no-install-recommends bash-completion binutils tmux zsh

# Look at a change the way a user does: git in a real terminal, with delta as its pager.
export HOME LANG=C.UTF-8
HOME=$(mktemp -d)
mkdir "$HOME/repo"
cd "$HOME/repo"
git config --global user.name Smoke
git config --global user.email smoke@example.com
git config --global core.pager delta
git config --global include.path /usr/share/delta/themes.gitconfig
git init -q
# Several changes, longer than the screen together: less leaves at once if everything
# fits.
{
  printf 'def answer():\n    return 41\n'
  printf 'x%d = 1\n' {1..60}
} >answer.py
git add answer.py
git commit -q -m first
sed -i -E '/(return|0 =)/s/1$/2/' answer.py

# Repeat a check until it holds, for at most 10 seconds.
wait_until() {
  local what=$1
  shift
  for _ in {1..50}; do
    ! "$@" || return 0
    sleep 0.2
  done
  tmux capture-pane -p >&2 || true
  fail "$what"
}
shows() { grep -qE "$1" <<<"$(tmux capture-pane -p)"; }
stopped() { ! tmux has-session 2>/dev/null; }

tmux new-session -d -x 120 -y 40 git diff
wait_until "delta does not show the change" shows 'return 42'
! shows '^\+' || fail "git shows the change without delta"
got=$(tmux capture-pane -p -e | grep 'return')
[[ $got == *$'\e[48;'* ]] || fail "delta does not colour the change: $got"
tmux send-keys q
wait_until "delta's pager does not quit" stopped

tmux new-session -d -x 120 -y 40 git -c delta.side-by-side=true diff
wait_until "delta does not show both versions side by side" shows 'return 41.*return 42'
tmux send-keys q
wait_until "delta's pager does not quit" stopped

# A theme from the installed file: colibri puts its own label before a changed file.
label=$(git config delta.colibri.file-modified-label)
plain=$(git diff | delta --paging never)
themed=$(git diff | delta --paging never --features colibri)
[[ $plain != *"$label"*answer.py* && $themed == *"$label"*answer.py* ]] ||
  fail "themes do not work: $themed"
cd /

got=$(bash -c '. /usr/share/bash-completion/bash_completion
  _completion_loader delta; complete -p delta' 2>&1 || true)
[[ $got == *"-F _delta"* ]] || fail "bash completion does not work: $got"
# shellcheck disable=SC2016
got=$(zsh -fc 'autoload -Uz compinit; compinit -D -u; echo $_comps[delta]')
[ "$got" = _delta ] || fail "zsh completion does not work: $got"
[ -s /usr/share/fish/vendor_completions.d/delta.fish ] || fail "fish completion is missing"

got=$(readelf -hW /usr/bin/delta)
[[ $got == *"DYN (Position-Independent"* ]] || fail "delta is not position-independent"
got=$(readelf -ldW /usr/bin/delta)
[[ $got == *GNU_RELRO* && $got == *BIND_NOW* ]] || fail "delta is built without full RELRO"
got=$(readelf --dyn-syms -W /usr/bin/delta)
[[ $got == *__vsnprintf_chk* ]] || fail "delta is built without _FORTIFY_SOURCE"

files=$(dpkg -L git-delta)
apt-get purge -qy git-delta
while IFS= read -r file; do
  [[ $file != *delta* ]] || [ ! -e "$file" ] || fail "$file is left behind"
done <<<"$files"

echo "PASS: $mode"
