#!/usr/bin/env bash
# Smoke test a package in a fresh container of its Debian release, one per mode.
#
# Usage: smoke-test.sh clean|upgrade VERSION DEB
#   clean    install on a system without tree-sitter-cli
#   upgrade  install over Debian's own tree-sitter-cli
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
    if ! apt-cache show tree-sitter-cli >/dev/null 2>&1; then
      echo "PASS: $mode, this Debian release has no tree-sitter-cli"
      exit 0
    fi
    apt-get install -qy tree-sitter-cli
    ;;
  *) fail "unknown mode $mode" ;;
esac

apt-get install -qy "$deb"

[ "$(command -v tree-sitter)" = /usr/bin/tree-sitter ] || fail "tree-sitter is not in /usr/bin"
got=$(tree-sitter --version)
[[ $got == "tree-sitter $version "* ]] || fail "expected tree-sitter $version, got $got"

# Everything a user needs to build a parser has to come with the package.
dir=$(mktemp -d)
cd "$dir"
cat >grammar.js <<'JS'
export default grammar({
  name: 'smoke',
  rules: {
    source_file: $ => repeat($.pair),
    pair: $ => seq(field('key', $.word), '=', field('value', $.number)),
    word: _ => /[a-z]+/,
    number: _ => /[0-9]+/,
  },
});
JS
echo 'answer = 42' >input
tree-sitter generate --js-runtime native || fail "cannot generate a parser"
tree-sitter build --output smoke.so . || fail "cannot build a parser"
got=$(tree-sitter parse --lib-path smoke.so --lang-name smoke --no-ranges input) ||
  fail "cannot parse with the built parser: $got"
got=$(tr -s ' \n' ' ' <<<"$got")
[ "$got" = "(source_file (pair key: (word) value: (number))) " ] || fail "wrong syntax tree: $got"
cd /

docs=/usr/share/doc/tree-sitter-cli
[ -s $docs/copyright ] || fail "license is missing"
grep -q . $docs/third-party/rquickjs-sys/*/quickjs/LICENSE || fail "third-party licenses are missing"
grep -q '^rust [0-9.]* (.*) https://' $docs/third-party/SOURCES && [ -d $docs/third-party/rust ] ||
  fail "license of Rust's standard library is missing"
dpkg --verify tree-sitter-cli || fail "installed files differ from the package"

apt-get install -qy --no-install-recommends bash-completion binutils zsh

got=$(bash -c '. /usr/share/bash-completion/bash_completion
  _completion_loader tree-sitter; complete -p tree-sitter' 2>&1 || true)
[[ $got == *"-F _tree"* ]] || fail "bash completion does not work: $got"
# shellcheck disable=SC2016
got=$(zsh -fc 'autoload -Uz compinit; compinit -D -u; echo $_comps[tree-sitter]')
[ "$got" = _tree-sitter ] || fail "zsh completion does not work: $got"

got=$(readelf -dW /usr/bin/tree-sitter)
[[ $got == *BIND_NOW* ]] || fail "tree-sitter is built without full RELRO"
got=$(readelf --dyn-syms -W /usr/bin/tree-sitter)
[[ $got == *__vsnprintf_chk* ]] || fail "tree-sitter is built without _FORTIFY_SOURCE"

apt-get remove -qy tree-sitter-cli
[ ! -e /usr/bin/tree-sitter ] || fail "tree-sitter is left behind"
[ ! -e /usr/share/doc/tree-sitter-cli ] || fail "documentation is left behind"

echo "PASS: $mode"
