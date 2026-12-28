# shellcheck shell=bash
# Sourced by build-deb.sh and upstream-tests.sh in the source directory, so that
# the tests run on code built the same way as the package.

CARGO_HOME=$PWD/target/cargo-home
# Debian's hardening flags for the C parts. Rust's own defaults already give a
# position-independent executable with full RELRO.
export DEB_BUILD_MAINT_OPTIONS=hardening=+all
CFLAGS="$(dpkg-buildflags --get CFLAGS) $(dpkg-buildflags --get CPPFLAGS)"
export CARGO_HOME CFLAGS
