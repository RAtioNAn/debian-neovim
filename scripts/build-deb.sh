#!/usr/bin/env bash
# Build neovim from source and package it. Runs as root in a container of the
# target Debian release.
#
# Usage: MAINTAINER="Name <mail>" build-deb.sh VERSION COMMIT REVISION OUT_DIR
set -euo pipefail

version=$1
commit=$2
revision=$3
mkdir -p "$4"
out=$(cd "$4" && pwd)
: "${MAINTAINER:?must be set}"
# shellcheck source=/dev/null
package_version=$version-$revision~deb$(. /etc/os-release && echo "$VERSION_ID")
packaging=$(cd "$(dirname "$0")/../packaging" && pwd)

export DEBIAN_FRONTEND=noninteractive
apt-get update -q
apt-get install -qy --no-install-recommends \
  build-essential ca-certificates cmake curl file gettext git ninja-build

src=$(mktemp -d)
cd "$src"
git init -q
git fetch -q --depth 1 https://github.com/neovim/neovim "$commit"
git checkout -q FETCH_HEAD

make CMAKE_BUILD_TYPE=Release

built=$(./build/bin/nvim --version | head -n 1)
if [ "$built" != "NVIM v$version" ]; then
  echo "error: expected NVIM v$version, built $built" >&2
  exit 1
fi

# Neovim statically links its dependencies, so ship their licenses as well.
licenses=$src/build/licenses
mkdir -p "$licenses/third-party"
cp LICENSE.txt "$licenses/copyright"
for dep in .deps/build/src/*/; do
  name=$(basename "$dep")
  found=$(find "$dep" -maxdepth 1 -type f \
    \( -iname 'license*' -o -iname 'copying*' -o -iname 'copyright*' \))
  [ -n "$found" ] || continue
  mkdir -p "$licenses/third-party/$name"
  while IFS= read -r file; do
    cp "$file" "$licenses/third-party/$name/"
  done <<<"$found"
done

cat >build/add-files.cmake <<CMAKE
file(COPY "$licenses/" DESTINATION "\${CPACK_TEMPORARY_DIRECTORY}/usr/share/doc/neovim")
file(COPY "$packaging/libexec/" DESTINATION "\${CPACK_TEMPORARY_DIRECTORY}/usr/libexec/neovim")
CMAKE

# neovim-runtime is a separate package in Debian and owns the same files.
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
  -D CPACK_DEBIAN_PACKAGE_CONFLICTS=neovim-runtime \
  -D CPACK_DEBIAN_PACKAGE_REPLACES=neovim-runtime \
  -D CPACK_DEBIAN_PACKAGE_PROVIDES="editor, neovim-runtime (= $package_version)"
rm -rf "$out/_CPack_Packages"
ls -l "$out"
