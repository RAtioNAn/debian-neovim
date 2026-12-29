#!/usr/bin/env bash
# Build neovim from source and package it. Runs as root in a container of the
# target Debian release.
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
packaging=$(cd "$(dirname "$0")/packaging" && pwd)

export DEBIAN_FRONTEND=noninteractive
apt-get update -q
apt-get install -qy --no-install-recommends \
  build-essential ca-certificates cmake curl file gettext git ninja-build

src=${5:-$(mktemp -d)}
cd "$src"
git init -q
git fetch -q --depth 1 https://github.com/neovim/neovim "$commit"
git checkout -q FETCH_HEAD

# Debian's hardening flags, which cmake takes from the environment. It ignores
# CPPFLAGS, and that is where _FORTIFY_SOURCE is.
export DEB_BUILD_MAINT_OPTIONS=hardening=+all
CFLAGS="$(dpkg-buildflags --get CFLAGS) $(dpkg-buildflags --get CPPFLAGS)"
LDFLAGS=$(dpkg-buildflags --get LDFLAGS)
export CFLAGS LDFLAGS

# cpack installs to /usr in any case, but nvim remembers the prefix it was built with
# and prefers its lib/nvim. For /usr, cmake would choose lib/<architecture> on Debian.
make CMAKE_BUILD_TYPE=Release CMAKE_EXTRA_FLAGS="-DENABLE_TRANSLATIONS=ON \
  -DCMAKE_INSTALL_PREFIX=/usr -DCMAKE_INSTALL_LIBDIR=lib"

built=$(./build/bin/nvim --version | head -n 1)
if [ "$built" != "NVIM v$version" ]; then
  echo "error: expected NVIM v$version, built $built" >&2
  exit 1
fi

# Neovim statically links its dependencies, so ship their licenses as well.
licenses=$src/build/licenses
third_party=$licenses/third-party
mkdir -p "$third_party"
cp LICENSE.txt "$licenses/copyright"
is_license=(-type f \( -iname 'licen[sc]e*' -o -iname 'copying*' -o -iname 'copyright*' \))
for dep in .deps/build/src/*/; do
  name=$(basename "$dep")
  case $name in *-build | *-stamp) continue ;; esac
  found=$(find "$dep" -maxdepth 1 "${is_license[@]}")
  [ -n "$found" ] || { echo "error: $name has no license file" >&2; exit 1; }
  mkdir "$third_party/$name"
  while IFS= read -r file; do
    cp "$file" "$third_party/$name/"
  done <<<"$found"
done
install -D -m 0644 .deps/build/src/treesitter/lib/src/unicode/LICENSE \
  "$third_party/treesitter/unicode/LICENSE"

# Its own repository also has code of other projects. Look at what is compiled into nvim:
# most directories have a license file, the rest have the license in their comments.
objects=$(ninja -C build -t inputs bin/nvim | grep '\.o$')
# shellcheck disable=SC2086
compiled=$(ninja -C build -t deps $objects | sed -n "s|^ *$src/\(src/.*/\)|\1|p" | sort -u)
names=$(cut -d/ -f2 <<<"${compiled:?no source files found}" | sort -u)
for name in $names; do
  while IFS= read -r file; do
    [ -z "$file" ] || install -D -m 0644 "$file" "$third_party/${file#src/}"
  done <<<"$(find "src/$name" "${is_license[@]}")"
  [ -z "$(find "src/$name" -maxdepth 1 "${is_license[@]}")" ] || continue
  # shellcheck disable=SC2046
  notices=$(awk '
    function finish() {
      if (tolower(comment) ~ /copyright/) printf "%s:\n\n%s\n", file, comment
      comment = ""
    }
    FNR == 1 { finish(); file = FILENAME; inside = 0 }
    inside || /^[ \t]*\/[\/*]/ {
      comment = comment $0 "\n"
      if ($0 ~ /^[ \t]*\/\*/) inside = 1
      if ($0 ~ /\*\//) inside = 0
      next
    }
    { finish() }
    END { finish() }
  ' $(grep "^src/$name/" <<<"$compiled"))
  if ! grep -qiE 'permission|redistribution' <<<"$notices"; then
    echo "error: src/$name has no license" >&2
    exit 1
  fi
  mkdir -p "$third_party/$name"
  echo "$notices" >"$third_party/$name/NOTICES"
done

# neovim's own install step leaves these out.
completions=$src/build/completions
install -D -m 0644 contrib/nvim.bash "$completions/bash-completion/completions/nvim"
install -D -m 0644 contrib/zsh-completion.zsh "$completions/zsh/vendor-completions/_nvim"
# The bash file ends with a failed test, and Debian 13's bash-completion then
# treats it as not loaded.
echo : >>"$completions/bash-completion/completions/nvim"

cat >build/add-files.cmake <<CMAKE
file(COPY "$licenses/" DESTINATION "\${CPACK_TEMPORARY_DIRECTORY}/usr/share/doc/neovim")
file(COPY "$packaging/libexec/" DESTINATION "\${CPACK_TEMPORARY_DIRECTORY}/usr/libexec/neovim")
file(COPY "$completions/" DESTINATION "\${CPACK_TEMPORARY_DIRECTORY}/usr/share")
CMAKE

# neovim-runtime is a separate package in Debian and owns the same files. The recommended
# packages are the same as Debian's: for Python plugins, the clipboard and hex dumps.
cd build
cpack -G DEB -B "$out" \
  -D CPACK_PRE_BUILD_SCRIPTS="$PWD/add-files.cmake" \
  -D CPACK_STRIP_FILES=ON \
  -D CPACK_DEBIAN_FILE_NAME=DEB-DEFAULT \
  -D CPACK_DEBIAN_PACKAGE_RELEASE="${package_version#*-}" \
  -D CPACK_DEBIAN_PACKAGE_MAINTAINER="$MAINTAINER" \
  -D CPACK_DEBIAN_PACKAGE_CONTROL_EXTRA="$packaging/postinst;$packaging/prerm" \
  -D CPACK_DEBIAN_PACKAGE_SECTION=editors \
  -D CPACK_DEBIAN_PACKAGE_HOMEPAGE=https://neovim.io \
  -D CPACK_DEBIAN_PACKAGE_RECOMMENDS="python3-pynvim, xclip | xsel | wl-clipboard, xxd" \
  -D CPACK_DEBIAN_PACKAGE_CONFLICTS=neovim-runtime \
  -D CPACK_DEBIAN_PACKAGE_REPLACES=neovim-runtime \
  -D CPACK_DEBIAN_PACKAGE_PROVIDES="editor, neovim-runtime (= $package_version)"
rm -rf "$out/_CPack_Packages"
ls -l "$out"
