# Neovim apt repository for Debian 13

Date: 2026-12-25. Status: approved 2026-12-25, refined during implementation.

> Addition: Debian 12 support. Each Debian release has its own pipeline
> (`debian-12.yml`, `debian-13.yml`) with its own revisions and GitHub Releases;
> the shared steps are in `build.yml`. Publishing is common to all of them
> (`publish.yml`), because Pages replaces the whole site on every deploy. We
> considered a single build on Debian 12 for both systems: half as many builds,
> but a failure on 12 would hold up 13 as well.

## Why

Debian 13 ships neovim 0.10.4, there is no backport, and we could not find a free
apt repository with a recent version. We need a public repository from which
anyone can install the latest stable neovim with plain `apt`.

## Goals

- A new stable release appears in the repository within a day, with no manual
  work.
- Debian 13, amd64 and arm64, built from source.
- A broken package is not published: users keep the previous version.

## Non-goals

- Nightly, Ubuntu, other Debian releases, our own patches.
- Splitting into `neovim` and `neovim-runtime`, source packages.

## Packaging approaches considered

- **neovim's `cpack` with our own parameters (chosen).** Needs almost no upkeep
  from release to release. Drawback: the neovim authors do not officially support
  it.
- **Our own `debian/` directory.** Closer to Debian standards, but more code and
  constant manual maintenance.
- **Repackaging the official binary.** The simplest, but it is not a build from
  source, and that is exactly what we want.

## How it works

One workflow, run once a day and by hand:

1. **check.** Takes the latest stable neovim release and compares it with the
   releases of our repository. No new version: stop. A version lower than the
   published one is never built. The tag is resolved to a commit hash right away,
   and both architectures are then built from that same commit.
2. **build** (amd64 and arm64, native runners, `debian:13` container).
   `make CMAKE_BUILD_TYPE=Release`, then `cpack -G DEB`.
3. **test** (clean `debian:13`, both architectures). All checks are required:
   - installation on a clean system, with the expected version;
   - `nvim --headless` runs Lua and parses a file with treesitter;
   - installation over Debian's `neovim` and `neovim-runtime`;
   - all six commands start `nvim`, and no links to it are left after removal.
4. **publish** (two jobs: `release` and `pages`). Puts the `.deb` files in the
   GitHub Releases of our repository, takes the last three versions from there,
   builds the indexes, signs them and deploys them to GitHub Pages.
5. **verify.** Installs neovim in a clean `debian:13` by following the README,
   from the real address.

GitHub Releases are the only place where state is kept; the Pages site is built
from scratch every time.

## Package

- Named `neovim`, with versions like `0.13.0-1~deb13`. An official `0.13.0-1`
  from Debian counts as newer, and `apt` will switch to it on its own.
- `Conflicts`, `Replaces` and `Provides` on `neovim-runtime`.
- `editor`, `vi`, `vim`, `ex`, `view` and `vimdiff` are registered through
  `update-alternatives` with priority 30, as in Debian's package. The scripts
  that come with neovim left a dangling `editor` link after replacing Debian's
  package and took `vim` away from an installed Vim.
- The Maintainer field names the maintainer of this repository, not neovim.io.
- The license texts of neovim and its bundled libraries are inside the package.

## Security

- A separate GPG key used only for this repository. It is stored in the secrets
  of a GitHub environment and available to a single job, `pages`. That job does
  not run any neovim code.
- The key does not expire: an expired key would break `apt update` for everyone
  at once. The revocation certificate is kept separately, outside GitHub.
- Third-party actions are pinned by commit hash, and token permissions are
  minimal.
- Publishing is automatic, with no manual approval. This is a deliberate choice:
  if a neovim release is compromised, it will end up here too.

## Operations

- GitHub disables schedules after 60 days without activity, and the gaps between
  neovim releases can be longer. The workflow re-enables itself through the API
  on every run.
- Failures are reported by GitHub's standard email.
- A manual run can rebuild the same version with a new revision (`-2~deb13`).

## Structure

```
.github/workflows/release.yml
scripts/check-release.sh
scripts/build-deb.sh
scripts/test-deb.sh
scripts/build-repo.sh
scripts/verify-repo.sh
packaging/         postinst, prerm, the ex, view and vimdiff wrappers
tests/check-release.sh
README.md          installation, removal, an "unofficial" notice
```

The logic lives in scripts rather than in YAML, so that builds and tests can be
run locally in Docker.

## What the owner has to provide

- A public GitHub repository with Pages enabled.
- Create the key, store it in the secrets and keep the revocation certificate.
- A name and address for the Maintainer field. Everyone will see them, so a
  GitHub noreply address is best.
