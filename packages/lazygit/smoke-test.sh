#!/usr/bin/env bash
# Smoke test a package in a fresh container of its Debian release, one per mode.
#
# Usage: smoke-test.sh clean|upgrade VERSION DEB
#   clean    install on a system without lazygit
#   upgrade  install over Debian's own lazygit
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
    if ! apt-cache show lazygit >/dev/null 2>&1; then
      echo "PASS: $mode, this Debian release has no lazygit"
      exit 0
    fi
    apt-get install -qy lazygit
    ;;
  *) fail "unknown mode $mode" ;;
esac

apt-get install -qy "$deb"

[ "$(command -v lazygit)" = /usr/bin/lazygit ] || fail "lazygit is not in /usr/bin"
[ -x /usr/bin/git ] || fail "git was not installed with the package"
got=$(lazygit --version)
[[ $got == *", version=$version, "* ]] || fail "expected lazygit $version, got $got"

[ -s /usr/share/doc/lazygit/copyright ] || fail "license is missing"
[ -s /usr/share/doc/lazygit/third-party/go/LICENSE ] || fail "Go's license is missing"
[ -s /usr/share/doc/lazygit/third-party/golang.org/x/sys/LICENSE ] ||
  fail "third-party licenses are missing"
dpkg --verify lazygit || fail "installed files differ from the package"

apt-get install -qy --no-install-recommends binutils tmux

# Commit a file the way a user does, in a real terminal.
export HOME LANG=C.UTF-8
HOME=$(mktemp -d)
mkdir -p "$HOME/.config/lazygit" "$HOME/repo"
printf 'disableStartupPopups: true\nupdate:\n  days: 0\n' >"$HOME/.config/lazygit/config.yml"
cd "$HOME/repo"
git config --global user.name Smoke
git config --global user.email smoke@example.com
git init -q
git commit -q --allow-empty -m first
echo hello >greeting.txt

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
staged() { [ "$(git diff --cached --name-only)" = greeting.txt ]; }
committed() { [ "$(git log -1 --format=%s --name-only | xargs)" = "add a greeting greeting.txt" ]; }
stopped() { ! tmux has-session 2>/dev/null; }

tmux new-session -d -x 120 -y 40 lazygit
wait_until "lazygit does not show the new file" shows greeting.txt
tmux send-keys Space
wait_until "lazygit does not stage the file" staged
tmux send-keys c
wait_until "lazygit does not ask for a commit message" shows "Commit summary"
tmux send-keys -l "add a greeting"
wait_until "lazygit does not take the commit message" shows "add a greeting"
tmux send-keys Enter
wait_until "lazygit does not commit the file" committed
tmux send-keys q
wait_until "lazygit does not quit" stopped
cd /

got=$(readelf -hW /usr/bin/lazygit)
[[ $got == *"DYN (Position-Independent"* ]] || fail "lazygit is not position-independent"
got=$(readelf -ldW /usr/bin/lazygit)
[[ $got == *GNU_RELRO* && $got == *BIND_NOW* ]] || fail "lazygit is built without full RELRO"

apt-get remove -qy lazygit
[ ! -e /usr/bin/lazygit ] || fail "lazygit is left behind"
[ ! -e /usr/share/doc/lazygit ] || fail "documentation is left behind"

echo "PASS: $mode"
