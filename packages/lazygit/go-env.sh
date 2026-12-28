# shellcheck shell=bash
# Sourced by build-deb.sh and upstream-tests.sh in the source directory, so that
# the tests run on code built the same way as the package.

# Debian's own Go is older than what lazygit asks for, also in backports. But since
# 1.21 Go can fetch another version of itself, and it checks the download against
# Go's public checksum database.
# shellcheck source=/dev/null
codename=$(. /etc/os-release && echo "$VERSION_CODENAME")
echo "deb http://deb.debian.org/debian $codename-backports main" \
  >/etc/apt/sources.list.d/backports.list
apt-get update -q
apt-get install -qy --no-install-recommends -t "$codename-backports" golang-go

# In the source tree, so that the tests do not download Go again. Go ignores
# directories that start with a dot.
export GOPATH=$PWD/.go GOCACHE=$PWD/.go/cache

# go.mod names the oldest version that works, such as 1.27.0. Take the newest patch
# release of it, which has the security fixes.
go_version=$(sed -nE 's/^go ([0-9]+\.[0-9]+).*/\1/p' go.mod)
go_version=$(cd / && GOTOOLCHAIN=local go list -m -f '{{.Version}}' "go@${go_version:?not found in go.mod}")
export GOTOOLCHAIN=go$go_version

# The libraries come with lazygit's source. Like the official binary, without cgo.
export GOFLAGS=-mod=vendor CGO_ENABLED=0
go version
