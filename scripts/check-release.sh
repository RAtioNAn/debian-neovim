#!/usr/bin/env bash
# Decide what to build and whether to publish.
#
# Usage: check-release.sh UPSTREAM_TAGS OWN_TAGS LIVE REBUILD
#   UPSTREAM_TAGS  release tags of the program, one per line (v0.13.0, 0.13.0 or v0.70)
#   OWN_TAGS       our release tags, one per line (0.13.0-1)
#   LIVE           release currently served by the apt repository, may be empty
#   REBUILD        "true" to rebuild the published version with a new revision
#
# Prints key=value lines suitable for $GITHUB_OUTPUT.
set -euo pipefail

version=$(sed -nE 's/^v?([0-9]+\.[0-9]+(\.[0-9]+)?)$/\1/p' <<<"$1" | sort -V | tail -n 1)
release_pattern='^[0-9]+\.[0-9]+(\.[0-9]+)?-[0-9]+$'
own=$(grep -E "$release_pattern" <<<"$2" | sort -V | tail -n 1 || true)
live=$3
rebuild=$4
# The tag of a deleted release cannot be reused, and its package may still be
# on the site, so the site counts as well when picking a revision.
last=$(printf '%s\n%s\n' "$own" "$live" | grep -E "$release_pattern" | sort -V | tail -n 1 || true)

if [ -z "$version" ]; then
  echo "error: no stable upstream release found" >&2
  exit 1
fi

last_version=${last%-*}
last_revision=${last##*-}
highest=$(printf '%s\n%s\n' "$last_version" "$version" | sort -V | tail -n 1)

build=true
if [ "$version" != "$last_version" ] && [ "$version" = "$highest" ]; then
  revision=1
elif [ "$version" = "$last_version" ] && { [ "$rebuild" = true ] || [ "$last" != "$own" ]; }; then
  revision=$((last_revision + 1))
else
  build=false
  version=$last_version
  revision=$last_revision
fi

release=$version-$revision
publish=$build
if [ "$live" != "$release" ]; then
  publish=true
fi

printf 'build=%s\nversion=%s\nrevision=%s\nrelease=%s\npublish=%s\n' \
  "$build" "$version" "$revision" "$release" "$publish"
