#!/usr/bin/env bash
# Smoke test a package in a fresh container of its Debian release, one per mode.
#
# Usage: smoke-test.sh clean|upgrade VERSION DEB
#   clean    install on a system without fonts-nerd-symbols
#   upgrade  install over Debian's own fonts-nerd-symbols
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
    if ! apt-cache show fonts-nerd-symbols >/dev/null 2>&1; then
      echo "PASS: $mode, this Debian release has no fonts-nerd-symbols"
      exit 0
    fi
    apt-get install -qy fonts-nerd-symbols
    ;;
  *) fail "unknown mode $mode" ;;
esac

apt-get install -qy --no-install-recommends \
  dbus fontconfig fonts-dejavu-core imagemagick xdotool xfce4-terminal xvfb

export HOME LANG=C.UTF-8
HOME=$(mktemp -d)
cd "$HOME"

# Repeat a check until it holds, for at most 30 seconds.
wait_until() {
  local what=$1
  shift
  for _ in {1..150}; do
    ! "$@" >/dev/null 2>&1 || return 0
    sleep 0.2
  done
  cat terminal.log >&2 || true
  fail "$what"
}

Xvfb :7 -screen 0 800x200x24 >xvfb.log 2>&1 &
xvfb=$!
export DISPLAY=:7
wait_until "Xvfb does not start" xdotool getmouselocation

# Save a picture of a terminal that shows the text, without a cursor.
picture() {
  local name=$1 text=$2 terminal
  printf '#!/bin/sh\nprintf "\\033[?25l"\necho "%s"\ntouch shown\nsleep 60\n' "$text" >show
  chmod +x show
  rm -f shown
  dbus-run-session -- xfce4-terminal --disable-server --hide-menubar --hide-scrollbar \
    --font 'monospace 20' --geometry 40x3+0+0 --title smoke -x "$HOME/show" \
    >terminal.log 2>&1 &
  terminal=$!
  wait_until "the terminal does not start" test -e shown
  wait_until "no window of the terminal" xdotool search --onlyvisible --name smoke
  # Two equal pictures in a row: the terminal has finished drawing.
  for _ in {1..50}; do
    sleep 0.5
    import -window root "$name.new.png"
    if [ -e "$name.png" ] && compare -metric AE "$name.png" "$name.new.png" null: 2>/dev/null &&
      [ "$(identify -format %k "$name.png")" -gt 5 ]; then
      kill "$terminal"
      wait "$terminal" 2>/dev/null || true
      return
    fi
    mv "$name.new.png" "$name.png"
  done
  fail "the terminal does not show $name"
}
text='Text Abc 0123 -> != {} [] | ~'
icons=$(printf '\uf07b \U000f0354 \ue7a8 \uea7b \uf31a \ue620 \uf4a9')
families() {
  local family
  for family in monospace sans serif 'DejaVu Sans Mono' 'No Such Font'; do
    fc-match --format '%{family} %{file}\n' "$family"
  done
}

if [ "$mode" = clean ]; then
  picture text-before "$text"
  picture icons-before "$icons"
  before=$(families)
fi

apt-get install -qy "$deb"
got=$(dpkg-query -W -f '${Version}' fonts-nerd-symbols)
[[ $got == "$version-"* ]] || fail "expected version $version, got $got"

dir=/usr/share/fonts/truetype/nerd-fonts-symbols
for name in "Symbols Nerd Font" "Symbols Nerd Font Mono"; do
  got=$(fc-match --format '%{file} %{fontversion}' "$name")
  [[ $got == "$dir/${name// /}-Regular.ttf "* ]] || fail "$name is not found: $got"
done

# One icon of each set, for a program that asks for an ordinary font.
while read -r code set; do
  for family in monospace 'DejaVu Sans Mono'; do
    got=$(fc-match --format '%{file}' "$family:charset=$code")
    [[ $got == "$dir/"* ]] || fail "icon $code of $set comes from $got"
  done
done <<'SETS'
ea7b Codicons
e7a8 Devicons
f07b Font Awesome
e200 Font Awesome Extension
f31a Font Logos
f0354 Material Design
f4a9 Octicons
e620 Seti-UI
e001 Pomicons
e0b4 Powerline Extra
e0a0 Powerline Symbols
23fb IEC Power Symbols
e300 Weather Icons
SETS

# DejaVu Sans has other characters in the places of some icons, so this font goes first.
order=$(fc-match -s --format '%{family}\n' monospace |
  grep -xE 'Symbols Nerd Font|DejaVu Sans' | head -n 1)
[ "$order" = "Symbols Nerd Font" ] || fail "programs look for icons in $order first"

if [ "$mode" = clean ]; then
  # Text keeps its font.
  [ "$(families)" = "$before" ] || fail "other fonts than before: $(families)"
  picture text-after "$text"
  picture icons-after "$icons"
  compare -metric AE text-before.png text-after.png null: 2>/dev/null ||
    fail "text looks different with the package"
  ! compare -metric AE icons-before.png icons-after.png null: 2>/dev/null ||
    fail "icons look the same with the package"
fi
kill "$xvfb"

docs=/usr/share/doc/fonts-nerd-symbols
[ -s $docs/copyright ] || fail "license is missing"
sets=$(grep -c ' https://' $docs/third-party/SOURCES)
[ "$sets" -ge 13 ] || fail "only $sets icon sets are listed"
texts=0
for dir_of_set in "$docs"/third-party/*/; do
  [ -s "$dir_of_set/LICENSE" ] || fail "no license in $dir_of_set"
  texts=$((texts + 1))
done
[ "$texts" = "$sets" ] || fail "$sets icon sets and $texts licenses"

dpkg --verify fonts-nerd-symbols || fail "installed files differ from the package"
apt-get purge -qy fonts-nerd-symbols
left=$(find / -xdev \( -name '*nerd-font*' -o -name '*nerd-symbols*' -o -name 'SymbolsNerd*' \) \
  -not -path '/proc/*' -not -path '/w/*' -not -path '/var/cache/apt/*' -not -path "$deb")
[ -z "$left" ] || fail "left behind: $left"
got=$(fc-list | grep -i nerd || true)
[ -z "$got" ] || fail "font is still in the cache: $got"

echo "PASS: $mode"
