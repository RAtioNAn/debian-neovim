#!/usr/bin/env bash
# Print what the tags of our releases of a package start with.
#
# Usage: tag-prefix.sh PACKAGE DEBIAN
set -euo pipefail

# neovim was the only package at first, so its tags do not name it.
if [ "$1" = neovim ]; then
  echo "deb$2-"
else
  echo "$1-deb$2-"
fi
