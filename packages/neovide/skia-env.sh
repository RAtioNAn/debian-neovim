# shellcheck shell=bash
# Prepare the build of Skia, the graphics library inside Neovide. Sourced by build-deb.sh
# and upstream-tests.sh after rust-env.sh, so that both use the same settings and the
# tests do not compile Skia again.

# clang 19 is the newest one that Debian 12 and 13 both have.
apt-get install -qy --no-install-recommends \
  clang-19 generate-ninja libclang-19-dev libfontconfig-dev ninja-build python3

# Without this the build downloads a Skia compiled by the rust-skia project.
export FORCE_SKIA_BUILD=1
export SKIA_GN_COMMAND=gn SKIA_NINJA_COMMAND=ninja
export CC=clang-19 CXX=clang++-19 LIBCLANG_PATH=/usr/lib/llvm-19/lib

CXXFLAGS="$(dpkg-buildflags --get CXXFLAGS) $(dpkg-buildflags --get CPPFLAGS)"
export CXXFLAGS
# Skia does not read these variables. It keeps its own level of optimisation.
skia_flags=
for flag in $CXXFLAGS; do
  case $flag in
    -g | -O*) ;;
    *) skia_flags+="\"$flag\"," ;;
  esac
done
export SKIA_GN_ARGS="extra_cflags+=[$skia_flags]"
