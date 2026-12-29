#!/usr/bin/env bash
# Smoke test a package in a fresh container of its Debian release, one per mode.
#
# Usage: SITE=URL smoke-test.sh clean|upgrade VERSION DEB
#   SITE     address of the published repository, Neovim comes from there
#   clean    install on a system without neovide
#   upgrade  install over Debian's own neovide
set -euo pipefail

mode=$1
version=$2
deb=$(realpath "$3")
: "${SITE:?must be set}"
scripts=$(cd "$(dirname "$0")/../../scripts" && pwd)

fail() {
  echo "FAIL: $*" >&2
  exit 1
}

export DEBIAN_FRONTEND=noninteractive
apt-get update -q
case "$mode" in
  clean) ;;
  upgrade)
    if ! apt-cache show neovide >/dev/null 2>&1; then
      echo "PASS: $mode, this Debian release has no neovide"
      exit 0
    fi
    apt-get install -qy neovide
    ;;
  *) fail "unknown mode $mode" ;;
esac

# Debian's own Neovim is too old for Neovide.
"$scripts/verify-repo.sh" "$SITE" neovim=0.12.0-1
apt-get install -qy "$deb"

[ "$(command -v neovide)" = /usr/bin/neovide ] || fail "neovide is not in /usr/bin"
got=$(neovide --version)
[ "$got" = "neovide $version" ] || fail "expected neovide $version, got $got"

apt-get install -qy --no-install-recommends \
  binutils desktop-file-utils imagemagick weston xdotool xvfb

# Neovide loads most of its libraries by name, so nothing else notices when one is
# missing in the dependencies.
depends=$(dpkg-query -W -f '${Depends}' neovide | sed 's/([^)]*)//g; s/,/\n/g' | tr -d ' ')
names=$(strings -a /usr/bin/neovide | sed 's/lib/\nlib/g' |
  grep -oE '^lib[A-Za-z0-9_+-]+\.so\.[0-9]+' | sort -u)
[[ $names == *libX11.so.6* && $names == *libwayland-client.so.0* ]] ||
  fail "names of the libraries not found: $names"
while IFS= read -r name; do
  path=$(ldconfig -p | awk -v name="$name" '$1 == name { path = $NF } END { print path }')
  [ -n "$path" ] || fail "$name is not installed"
  package=$(dpkg -S "*/$name" | sed -n '1s/[:,].*//p')
  grep -qxF "$package" <<<"$depends" || fail "$name: no dependency on $package"
done <<<"$names"

# Repeat a check until it holds, for at most 30 seconds.
wait_until() {
  local what=$1
  shift
  for _ in {1..150}; do
    ! "$@" 2>/dev/null || return 0
    sleep 0.2
  done
  cat "$HOME/neovide.log" >&2 || true
  fail "$what"
}
# Ask the Neovim inside the window.
ask() { nvim --server "$HOME/nvim.sock" --remote-expr "$1"; }
answers() { [ "$(ask "$1")" = "$2" ]; }

export HOME LANG=C.UTF-8 LIBGL_ALWAYS_SOFTWARE=1
HOME=$(mktemp -d)
cd "$HOME"

# X11: open a file, type into the window and save.
Xvfb :7 -screen 0 1200x800x24 >xvfb.log 2>&1 &
xvfb=$!
export DISPLAY=:7
wait_until "Xvfb does not start" xdotool getmouselocation
echo "second line" >smoke.txt
neovide --size=1000x640 smoke.txt -- --clean --listen "$HOME/nvim.sock" >neovide.log 2>&1 &
neovide=$!
wait_until "Neovim does not start in the window" answers v:vim_did_enter 1
wait_until "no window with the name of the file" \
  xdotool search --onlyvisible --name smoke.txt
xdotool search --onlyvisible --name smoke.txt windowfocus --sync
xdotool type --delay 50 "Ofirst line"
wait_until "typed text does not arrive" answers "getline(1)" "first line"
drawn() { [ "$(import -window root png:- | identify -format %k -)" -gt 20 ]; }
wait_until "the window is empty" drawn
xdotool key Escape
xdotool type --delay 50 ":wq"
xdotool key Return
wait "$neovide" || fail "neovide does not quit: $(cat neovide.log)"
[ "$(<smoke.txt)" = $'first line\nsecond line' ] || fail "file is not saved: $(<smoke.txt)"
kill "$xvfb"
unset DISPLAY

# Wayland, with no X server left.
export XDG_RUNTIME_DIR=$HOME/run WAYLAND_DISPLAY=smoke
mkdir -m 0700 "$XDG_RUNTIME_DIR"
case $(weston --version) in
  "weston 10."*) options=(--backend=headless-backend.so --use-gl) ;;
  *) options=(--backend=headless --renderer=gl) ;;
esac
WAYLAND_DISPLAY='' weston "${options[@]}" --socket=smoke --idle-time=0 >weston.log 2>&1 &
weston=$!
wait_until "weston does not start" test -S "$XDG_RUNTIME_DIR/smoke"
neovide -- --clean --listen "$HOME/nvim.sock" >neovide.log 2>&1 &
neovide=$!
wait_until "Neovide does not start in Wayland" answers g:neovide_version "$version"
nvim --server "$HOME/nvim.sock" --remote-send '<Cmd>qa!<CR>'
wait "$neovide" || fail "neovide does not quit in Wayland: $(cat neovide.log)"
kill "$weston"

menu=/usr/share/applications/neovide.desktop
desktop-file-validate $menu || fail "menu entry is wrong"
grep -q '^Exec=neovide ' $menu || fail "menu entry does not start neovide"
grep -qx 'Icon=neovide' $menu || fail "menu entry has another icon"
[ -s /usr/share/icons/hicolor/scalable/apps/neovide.svg ] || fail "icon is missing"
for size in 16x16 32x32 48x48 256x256; do
  got=$(identify -format '%wx%h' /usr/share/icons/hicolor/$size/apps/neovide.png)
  [ "$got" = $size ] || fail "icon $size is $got"
done

docs=/usr/share/doc/neovide
[ -s $docs/copyright ] || fail "license is missing"
for name in expat fonts freetype harfbuzz icons icu nvim-rs skia winit zlib; do
  [ -d $docs/third-party/$name ] || fail "license of $name is missing"
done
grep -q '^rust [0-9.]* (.*) https://' $docs/third-party/SOURCES && [ -d $docs/third-party/rust ] ||
  fail "license of Rust's standard library is missing"
grep -q '^nvim-rs [0-9.]* (.*) https://' $docs/third-party/SOURCES ||
  fail "list of libraries is missing"
grep -qE '^skia https://.*/tree/[0-9a-f]{40}$' $docs/third-party/SOURCES ||
  fail "the commit of Skia is missing in the list"
grep -q '^freetype https://.*@[0-9a-f]*$' $docs/third-party/SOURCES ||
  fail "libraries of Skia are missing in the list"

got=$(readelf -hW /usr/bin/neovide)
[[ $got == *"DYN (Position-Independent"* ]] || fail "neovide is not position-independent"
got=$(readelf -ldW /usr/bin/neovide)
[[ $got == *GNU_RELRO* && $got == *BIND_NOW* ]] || fail "neovide is built without full RELRO"
got=$(readelf --dyn-syms -W /usr/bin/neovide)
[[ $got == *__memcpy_chk* && $got == *__stack_chk_fail* ]] ||
  fail "Skia is built without hardening"

dpkg --verify neovide || fail "installed files differ from the package"
files=$(dpkg -L neovide)
apt-get purge -qy neovide
while IFS= read -r file; do
  [[ $file != */neovide* ]] || [ ! -e "$file" ] || fail "$file is left behind"
done <<<"$files"

echo "PASS: $mode"
