#!/usr/bin/env bash
# Run the project's own checks of its font-patcher and compare our fonts with the official
# ones. Runs as root in a container of the same Debian release.
#
# Usage: upstream-tests.sh SRC_DIR
#   SRC_DIR  source tree left by build-deb.sh
set -euo pipefail

src=$1
here=$(cd "$(dirname "$0")" && pwd)

export DEBIAN_FRONTEND=noninteractive LANG=C.UTF-8
apt-get update -q
apt-get install -qy --no-install-recommends ca-certificates curl fontconfig \
  fontforge-nox python3-fontforge python3-fonttools python3-numpy xz-utils

cd "$src"
work=$(mktemp -d)
failed=0
fail() {
  echo "FAIL: $*" >&2
  failed=1
}

# The steps of .github/workflows/font-patcher.yml: add the icons to other fonts.
patch() {
  local log=$1
  shift
  fontforge --script ./font-patcher "$@" --quiet --no-progressbars --outputdir "$work" \
    >"$work/$log.log" 2>&1
}
fonts=src/unpatched-fonts
declare -A jobs
patch hack "$fonts/Hack/Hack-Regular.ttf" --complete --experimental check-glyph-count &
jobs[hack]=$!
patch hack-mono "$fonts/Hack/Hack-Regular.ttf" --complete --mono &
jobs[hack-mono]=$!
patch cascadia "$fonts/CascadiaCode/CascadiaCode-Bold-vtt.ttf" --complete &
jobs[cascadia]=$!
patch ubuntu "$fonts/UbuntuMono/UbuntuMono-R.ttf" &
jobs[ubuntu]=$!
for name in "${!jobs[@]}"; do
  if wait "${jobs[$name]}"; then
    echo "ok: icons added, $name"
  else
    cat "$work/$name.log" >&2
    fail "icons not added, $name"
  fi
done

for expected in "HackNerdFont-Regular.ttf:Hack Nerd Font" \
  "HackNerdFontMono-Regular.ttf:Hack Nerd Font Mono" \
  "CaskaydiaCoveNerdFont-Bold.ttf:CaskaydiaCove Nerd Font" \
  "UbuntuMonoNerdFont-Regular.ttf:UbuntuMono Nerd Font"; do
  file=${expected%%:*}
  family=$(fc-scan --format '%{family}' "$work/$file" || true)
  if [[ ,$family, == *",${expected#*:},"* ]]; then
    echo "ok: name of $file"
  else
    fail "$file has the name '$family'"
  fi
done

python3 - "$fonts/Hack/Hack-Regular.ttf" "$work"/*.ttf <<'PYTHON' || failed=1
import sys
from fontTools.ttLib import TTFont
from fontTools.ttLib.sfnt import calcChecksum

source, *patched = sys.argv[1:]
for path in patched:
    with open(path, "rb") as file:
        if calcChecksum(file.read()) != 0xB1B0AFBA:
            sys.exit(f"FAIL: checksum of {path}")
    print(f"ok: checksum of {path}")
size = TTFont(source)["head"].lowestRecPPEM
for path in patched:
    if "/HackNerdFont-" in path and TTFont(path)["head"].lowestRecPPEM != size:
        sys.exit(f"FAIL: smallest size of {path}")
print("ok: smallest size")
PYTHON

# Our own check: the fonts in the package against the official ones.
version=$(sed -n 's/^version = "\(.*\)"$/\1/p' font-patcher)
mkdir "$work/official"
curl -fsSL --retry 3 \
  "https://github.com/ryanoasis/nerd-fonts/releases/download/v$version/NerdFontsSymbolsOnly.tar.xz" |
  tar -xJ -C "$work/official"
compare=()
for font in SymbolsNerdFont-Regular.ttf SymbolsNerdFontMono-Regular.ttf; do
  "$here/compare-fonts.py" "$src/built/$font" "$work/official/$font" &
  compare+=("$!")
done
for job in "${compare[@]}"; do
  wait "$job" || failed=1
done

[ "$failed" = 0 ] || exit 1
echo "PASS: all checks"
