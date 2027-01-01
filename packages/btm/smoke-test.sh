#!/usr/bin/env bash
# Smoke test a package in a fresh container of its Debian release, one per mode.
#
# Usage: smoke-test.sh clean|upgrade VERSION DEB
#   clean    install on a system without btm
#   upgrade  install over Debian's own btm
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
    if ! apt-cache show btm >/dev/null 2>&1; then
      echo "PASS: $mode, this Debian release has no btm"
      exit 0
    fi
    apt-get install -qy btm
    ;;
  *) fail "unknown mode $mode" ;;
esac

apt-get install -qy "$deb"

[ "$(command -v btm)" = /usr/bin/btm ] || fail "btm is not in /usr/bin"
got=$(btm --version)
[ "$got" = "bottom $version" ] || fail "expected bottom $version, got $got"

docs=/usr/share/doc/btm
[ -s $docs/copyright ] || fail "license is missing"
grep -q . $docs/third-party/ratatui/*/LICENSE || fail "third-party licenses are missing"
grep -q '^rust [0-9.]* (.*) https://' $docs/third-party/SOURCES && [ -d $docs/third-party/rust ] ||
  fail "license of Rust's standard library is missing"
grep -q '^ratatui [0-9.]* (.*) https://' $docs/third-party/SOURCES ||
  fail "list of libraries is missing"
[ -s /usr/share/applications/bottom.desktop ] || fail "menu entry is missing"
icon=$(sed -n 's/^Icon=//p' /usr/share/applications/bottom.desktop)
[ -s "/usr/share/icons/hicolor/scalable/apps/$icon.svg" ] || fail "icon $icon is missing"

apt-get install -qy --no-install-recommends bash-completion binutils man-db tmux zsh

# Use it the way a user does, in a real terminal.
export HOME LANG=C.UTF-8
HOME=$(mktemp -d)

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
shows() { [[ $(tmux capture-pane -p) == *"$1"* ]]; }
stopped() { ! tmux has-session 2>/dev/null; }

# A process with a name of its own to look for.
cp /usr/bin/sleep /usr/bin/smoke-process
smoke-process 300 &
tmux new-session -d -x 160 -y 50 btm
wait_until "btm does not show the processor" shows CPU
wait_until "btm does not show the memory" shows RAM
# Opens the search in the list of processes.
tmux send-keys /
wait_until "btm does not open the search" shows "Esc"
tmux send-keys -l smoke-pro
wait_until "btm does not find a process" shows smoke-process
tmux send-keys Escape
tmux send-keys q
wait_until "btm does not quit" stopped
kill %1
rm /usr/bin/smoke-process

got=$(man -P cat btm 2>&1 || true)
[[ $got == *"btm"*"--battery"* ]] || fail "manual page does not work: ${got:0:200}"
got=$(bash -c '. /usr/share/bash-completion/bash_completion
  _completion_loader btm; complete -p btm' 2>&1 || true)
[[ $got == *"-F _btm"* ]] || fail "bash completion does not work: $got"
# shellcheck disable=SC2016
got=$(zsh -fc 'autoload -Uz compinit; compinit -D -u; echo $_comps[btm]')
[ "$got" = _btm ] || fail "zsh completion does not work: $got"
[ -s /usr/share/fish/vendor_completions.d/btm.fish ] || fail "fish completion is missing"

got=$(readelf -hW /usr/bin/btm)
[[ $got == *"DYN (Position-Independent"* ]] || fail "btm is not position-independent"
got=$(readelf -ldW /usr/bin/btm)
[[ $got == *GNU_RELRO* && $got == *BIND_NOW* ]] || fail "btm is built without full RELRO"

dpkg --verify btm || fail "installed files differ from the package"
files=$(dpkg -L btm)
apt-get purge -qy btm
while IFS= read -r file; do
  [[ $file != */btm* && $file != */bottom* ]] || [ ! -e "$file" ] || fail "$file is left behind"
done <<<"$files"

echo "PASS: $mode"
