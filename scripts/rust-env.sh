# shellcheck shell=bash
# Prepare Rust for a package. Sourced as root by build-deb.sh and upstream-tests.sh
# in the source directory, so that the tests run on code built the same way as the
# package.

# Debian updates rustc-web for its browsers, so it is much newer than rustc.
apt-get install -qy --no-install-recommends \
  build-essential ca-certificates cargo-web git jq rustc-web

# In the source tree, so that the tests do not download everything again.
export CARGO_HOME=$PWD/target/cargo-home
# Debian's hardening flags for the C parts. Rust's own defaults already give a
# position-independent executable with full RELRO.
export DEB_BUILD_MAINT_OPTIONS=hardening=+all
CFLAGS="$(dpkg-buildflags --get CFLAGS) $(dpkg-buildflags --get CPPFLAGS)"
export CFLAGS

# Install the newest official Rust in the directory $1.
install_official_rust() {
  # The key that signs Rust releases. Debian has the same one in
  # debian/upstream/signing-key.asc of its rustc package.
  local key=108F66205EAEB0AAA8DD5E1C85AB96E6FA1BE5FE
  local site=https://static.rust-lang.org work version name
  apt-get install -qy --no-install-recommends curl gnupg xz-utils
  work=$(mktemp -d)
  version=$(curl -fsS "$site/dist/channel-rust-stable.toml" |
    sed -nE '/^\[pkg\.rust\]$/{n;s/^version = "([0-9.]+) .*/\1/p}')
  name=rust-${version:?no version of Rust found}-$2
  curl -fsS -o "$work/key" "$site/rust-key.gpg.ascii"
  curl -fsS -o "$work/$name.tar.xz" "$site/dist/$name.tar.xz"
  curl -fsS -o "$work/$name.tar.xz.asc" "$site/dist/$name.tar.xz.asc"
  mkdir -m 0700 "$work/gnupg"
  gpg --homedir "$work/gnupg" --batch --quiet --import "$work/key"
  gpg --homedir "$work/gnupg" --batch --status-fd 1 \
    --verify "$work/$name.tar.xz.asc" "$work/$name.tar.xz" >"$work/status" || true
  if ! grep -qE "^\[GNUPG:\] VALIDSIG .* $key$" "$work/status"; then
    echo "error: $name.tar.xz is not signed with the key of the Rust project" >&2
    return 1
  fi
  tar -C "$work" -xJf "$work/$name.tar.xz"
  "$work/$name/install.sh" --prefix="$1" --disable-ldconfig \
    --components="rustc,cargo,rust-std-$2"
  rm -r "$work"
}

# Is Debian's Rust new enough? Its cargo can be too old even to read the project's files,
# and then this fails too.
debian_rust_is_enough() {
  local needed
  needed=$(cargo metadata --locked --format-version 1 --filter-platform "$1" |
    jq -r '.packages[].rust_version // empty' | sort -V | tail -n 1) &&
    dpkg --compare-versions "$(rustc --version | cut -d' ' -f2)" ge "${needed:-0}"
}

rust_target=$(rustc -vV | sed -n 's/^host: //p')
# The tests find the one that the build has installed.
if [ ! -x target/rust/bin/cargo ] && ! debian_rust_is_enough "$rust_target"; then
  echo "A newer Rust is needed, Debian has $(rustc --version)"
  install_official_rust "$PWD/target/rust" "$rust_target"
fi
if [ -x target/rust/bin/cargo ]; then
  export PATH=$PWD/target/rust/bin:$PATH
fi
rustc --version
