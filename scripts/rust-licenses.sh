#!/usr/bin/env bash
# Rust libraries are linked statically, so a package has to contain their licenses.
# Runs in the source directory, after rust-env.sh.
#
# Usage: rust-licenses.sh PACKAGE DOC_DIR [CRATE...]
#   PACKAGE  the crate that becomes the program
#   DOC_DIR  documentation directory of the Debian package
#   CRATE    libraries known to have no license file, checked by hand. The package
#            names their license and the address of their source instead.
set -euo pipefail

package=$1
out=$2/third-party
shift 2
no_license_file=" $* "

target=$(rustc -vV | sed -n 's/^host: //p')
metadata=$(mktemp)
cargo metadata --locked --format-version 1 --filter-platform "$target" >"$metadata"
linked=$(cargo tree --locked --package "$package" --edges normal,no-proc-macro \
  --target "$target" --prefix none --format '{p}' | cut -d' ' -f1,2 | sort -u)

mkdir -p "$out"
echo "Libraries linked into this program, with the address of their source:" >"$out/SOURCES"

# Rust's standard library is a part of every program.
rust=$(rustc -vV | sed -n 's/^release: //p')
echo "rust $rust (MIT OR Apache-2.0) https://github.com/rust-lang/rust/tree/$rust" >>"$out/SOURCES"
sysroot=$(rustc --print sysroot)
if [ "$sysroot" = /usr ]; then
  install -D -m 0644 /usr/share/doc/libstd-rust-web-dev/copyright "$out/rust/copyright"
else
  install -D -m 0644 -t "$out/rust" "$sysroot"/share/doc/rust/COPYRIGHT-library.html
  install -D -m 0644 -t "$out/rust/licenses" "$sysroot"/share/doc/rust/licenses/*
fi

while read -r name version; do
  version=${version#v}
  # Empty for the parts of the program itself.
  crate=$(jq -r --arg name "$name" --arg version "$version" '.packages[]
    | select(.name == $name and .version == $version and .source != null)
    | [.manifest_path, .license, .repository, .source] | map(. // "") | join("|")' "$metadata")
  [ -n "$crate" ] || continue
  IFS='|' read -r manifest license repository source <<<"$crate"
  [[ $source != registry+* ]] || source=https://crates.io/crates/$name/$version
  echo "$name $version ($license) $source" >>"$out/SOURCES"

  # A program can have two versions of one library.
  licenses=$out/$name/$version
  dir=$(dirname "$manifest")
  found=$(cd "$dir" && find . -name tests -prune -o -type f \( -iname 'licen[sc]e*' \
    -o -iname 'copying*' -o -iname 'copyright*' -o -iname 'unlicense*' -o -iname 'notice*' \) \
    -print)
  if [ -n "$found" ]; then
    while IFS= read -r file; do
      install -D -m 0644 "$dir/$file" "$licenses/$file"
    done <<<"$found"
  elif [[ $no_license_file == *" $name "* ]]; then
    mkdir -p "$licenses"
    printf 'License: %s\nSource: %s\n' "$license" "$repository" >"$licenses/LICENSE"
  else
    echo "error: $name ($license, $repository) has no license file" >&2
    exit 1
  fi
done <<<"$linked"
