#!/usr/bin/env bash
# Build the icon fonts of Nerd Fonts from source and package them. Runs as root in a
# container of the target Debian release.
#
# Usage: MAINTAINER="Name <mail>" build-deb.sh VERSION COMMIT REVISION OUT_DIR [SRC_DIR]
#   SRC_DIR  empty directory to build in and leave for upstream-tests.sh, absolute path
set -euo pipefail

version=$1
commit=$2
revision=$3
mkdir -p "$4"
out=$(cd "$4" && pwd)
: "${MAINTAINER:?must be set}"
# shellcheck source=/dev/null
package_version=$version-$revision~deb$(. /etc/os-release && echo "$VERSION_ID")
here=$(cd "$(dirname "$0")" && pwd)
scripts=$(cd "$here/../../scripts" && pwd)

export DEBIAN_FRONTEND=noninteractive
apt-get update -q
apt-get install -qy --no-install-recommends \
  ca-certificates dpkg-dev fontforge-nox git python3-fontforge

src=${5:-$(mktemp -d)}
cd "$src"
git init -q
git remote add origin https://github.com/ryanoasis/nerd-fonts
# The repository has several GB of finished fonts. Leave out what is not needed here and
# in the project's own checks.
git sparse-checkout set --no-cone '/*' '!/css' '!/images' '!/patched-fonts' \
  '!/src/unpatched-fonts/*' /src/unpatched-fonts/NerdFontsSymbolsOnly \
  /src/unpatched-fonts/CascadiaCode /src/unpatched-fonts/Hack /src/unpatched-fonts/UbuntuMono
git fetch -q --depth 1 --filter=blob:none origin "$commit"
git checkout -q FETCH_HEAD

SOURCE_DATE_EPOCH=$(git log -1 --format=%ct)
export SOURCE_DATE_EPOCH LANG=C.UTF-8
fonts=$src/built
mkdir "$fonts"
# The same options as in the project's gotta-patch-em-all-font-patcher!.sh.
patch() {
  local font=src/unpatched-fonts/NerdFontsSymbolsOnly
  fontforge -quiet -script font-patcher "$font/NerdFontsSymbolsNerdFontBlank.sfd" \
    --quiet --configfile="$font/config.cfg" --complete --no-progressbars \
    --outputdir "$fonts" "$@"
}
patch &
regular=$!
patch --mono &
mono=$!
wait "$regular"
wait "$mono"

for name in SymbolsNerdFont SymbolsNerdFontMono; do
  # shellcheck disable=SC2016
  built=$(fontforge -quiet -lang=ff -c 'Open($1); Print($fontversion)' \
    "$fonts/$name-Regular.ttf" 2>/dev/null)
  if [[ $built != *";Nerd Fonts $version" ]]; then
    echo "error: expected Nerd Fonts $version, built $built" >&2
    exit 1
  fi
done

root=$(mktemp -d)
chmod 0755 "$root"
share=$root/usr/share
# The same places as in Debian's own package.
install -D -m 0644 -t "$share/fonts/truetype/nerd-fonts-symbols" "$fonts"/*.ttf
config=10-nerd-font-symbols.conf
install -D -m 0644 "$config" "$share/fontconfig/conf.avail/$config"
mkdir -p "$root/etc/fonts/conf.d"
ln -s "/usr/share/fontconfig/conf.avail/$config" "$root/etc/fonts/conf.d/$config"

docs=$share/doc/fonts-nerd-symbols
install -D -m 0644 LICENSE "$docs/copyright"
# Some icon sets come without their license. Those texts are from the sets' own projects.
glyphs=src/glyphs
declare -A licenses=(
  ["Codicons"]=$glyphs/codicons/LICENSE.txt
  ["Devicons"]=$here/licenses/devicons
  ["extraglyphs"]=src/unpatched-fonts/Hack/LICENSE.md
  ["Font Awesome"]=$glyphs/font-awesome/LICENSE.txt
  ["Font Awesome Extension"]=$here/licenses/font-awesome-extension
  ["Font Logos"]=$here/licenses/font-logos
  ["MaterialDesign"]=$glyphs/materialdesign/LICENSE
  ["Octicons"]=$glyphs/octicons/LICENSE
  ["Seti and original"]=$here/licenses/seti-ui
  ["Pomicons"]=$glyphs/pomicons/LICENSE
  ["Powerline Extra"]=$glyphs/powerline-extra/LICENSE
  ["Powerline Symbols"]=$glyphs/powerline-symbols/LICENSE.txt
  ["Power Symbols IEC"]=$here/licenses/iec-power-symbols
  ["Weather Icons"]=$glyphs/weather-icons/OFL.txt
)
sources=$docs/third-party/SOURCES
mkdir "$docs/third-party"
cat >"$sources" <<'TEXT'
The icon sets in this font. Nerd Fonts changed the size and the character codes of the
icons and corrected some of them.

TEXT
count=0
while IFS='|' read -r _ name url set_version license _; do
  read -r name <<<"$name"
  read -r url <<<"$url"
  read -r set_version <<<"$set_version"
  read -r license <<<"$license"
  from=${licenses[$name]:-}
  [ -n "$from" ] || { echo "error: no license for the icon set $name" >&2; exit 1; }
  target=$docs/third-party/${name// /-}
  mkdir "$target"
  if [ -d "$from" ]; then
    install -m 0644 -t "$target" "$from"/*
  else
    install -m 0644 "$from" "$target/LICENSE"
  fi
  echo "$name $set_version ($license) $url" >>"$sources"
  count=$((count + 1))
done < <(grep -E '^\|.*\| *https://' "$glyphs/README.md")
if [ "$count" -ne "${#licenses[@]}" ]; then
  echo "error: ${#licenses[@]} icon sets expected, $count listed" >&2
  exit 1
fi

"$scripts/pack-deb.sh" "$root" "$here/control" "$package_version" "$out"
