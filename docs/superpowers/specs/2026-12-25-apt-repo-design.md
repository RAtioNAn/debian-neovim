# Neovim apt repository for Debian 12 and 13

Date: 2026-12-25. Status: implemented. Describes the repository as it is now;
`docs/maintenance.md` has the instructions for running it.

## Why

Debian 13 ships neovim 0.10.4 and Debian 12 ships 0.7.2. There is no backport,
and we could not find a free apt repository with a recent version. We need a
public repository from which anyone can install the latest stable neovim with
plain `apt`.

## Goals

- A new stable release appears in the repository within a day, with no manual
  work.
- Debian 12 and 13, amd64 and arm64, built from source.
- A broken package or a broken repository is not published: users keep the
  previous version.

## Non-goals

- Nightly, Ubuntu, other Debian releases, our own patches.
- Splitting into `neovim` and `neovim-runtime`, source packages.

## Approaches considered

Packaging:

- **neovim's `cpack` with our own parameters (chosen).** Needs almost no upkeep
  from release to release. Drawback: the neovim authors do not officially support
  it.
- **Our own `debian/` directory.** Closer to Debian standards, but more code and
  constant manual maintenance.
- **Repackaging the official binary.** The simplest, but it is not a build from
  source, and that is exactly what we want.

Two Debian releases:

- **A pipeline for each release (chosen).** Each one builds, numbers and releases
  its own packages, so a failure on one does not hold up the other.
- **One build on Debian 12 for both.** Half as many builds, but a failure on 12
  would hold up 13 as well.

Publishing is shared either way, because GitHub Pages replaces the whole site on
every deploy.

## How it works

`debian-12.yml` and `debian-13.yml` run once a day and by hand. Each calls
`build.yml` and then, if there is something to publish, `publish.yml`.

`build.yml`, for one Debian release:

1. **check.** Takes the latest stable neovim release and compares it with our own
   releases and with the version on the site. Nothing new: stop. The tag is
   resolved to a commit hash right away, and both architectures are then built
   from that same commit.
2. **package** (amd64 and arm64, native runners, a container of the target Debian
   release). `make CMAKE_BUILD_TYPE=Release` with translations and Debian's
   hardening flags, then `cpack -G DEB`. Then two sets of tests, both required.

   Smoke tests of the package, in clean containers:
   - installation on a clean system, with the expected version;
   - `nvim --headless` runs Lua, loads every treesitter parser in the package, and
     edits and saves a file;
   - messages are translated, and bash and zsh complete `nvim`;
   - the binary and the parsers have full RELRO, and `_FORTIFY_SOURCE` is on;
   - installation over Debian's `neovim` and `neovim-runtime`;
   - all six commands start `nvim`, and no links to it are left after removal;
   - no `rvim` or `rview` link is left from Debian 12's package.

   neovim's own `unittest`, `oldtest` and `functionaltest`, on the source tree the
   package was built from. neovim's CI runs them too, but not with Debian's
   libraries and hardening flags. Tests that cannot pass here for reasons outside
   the package are listed by name, with the reason, in `scripts/test-neovim.sh`.
   A failure stops the release, and the site keeps serving the previous build.
3. **release.** Puts both `.deb` files in a GitHub release such as
   `deb13-0.13.0-1`.
4. **keepalive** (scheduled runs only). See Operations.

`publish.yml`, for all Debian releases together:

1. **pages.** Takes the last three builds of each Debian release from GitHub
   Releases, builds the indexes and signs them. Checks the result with `apt`
   before the upload: checksums of every index, the signature, the offered
   version and a package download for each Debian release and architecture. Then
   deploys to GitHub Pages.
2. **verify.** Installs neovim in a clean container of each Debian release, on
   both architectures, from the real address. It first waits up to 15 minutes for
   the CDN to serve a consistent set of files.

GitHub Releases are the main record of what has been built, and the site is built
from them from scratch every time. If a deploy fails, the next daily run sees
that the site is behind and publishes again without a rebuild.

## Version and revision

- Packages are versioned like `0.13.0-1~deb13` and `0.13.0-1~deb12`. An official
  package from Debian replaces ours once its version is higher. `0.13.0-1` is
  higher than our `0.13.0-1~deb13`, but not than a later revision such as
  `0.13.0-4~deb13`.
  At the same version and revision, `~deb13` counts as newer than `~deb12`, so
  upgrading Debian also upgrades neovim. The two pipelines number their revisions
  separately; if Debian 12 is ahead, its package stays until the next version.
- A new neovim version starts at revision 1. A manual rebuild takes the next
  revision.
- A version lower than the published one is never built.
- The revision continues from the higher of our latest release and the version on
  the site. Releases are immutable, so the tag of a deleted one cannot be used
  again; starting from 1 would fail on every run.

## Package

- Named `neovim`, with `Conflicts`, `Replaces` and `Provides` on
  `neovim-runtime`.
- `editor`, `vi`, `vim`, `ex`, `view` and `vimdiff` are registered through
  `update-alternatives` with priority 30, as in Debian's package. The scripts
  that come with neovim left a dangling `editor` link after replacing Debian's
  package and took `vim` away from an installed Vim.
- Debian 12's package also registers `rvim` and `rview`. This package has no such
  commands and removes the links left behind.
- The Maintainer field names the maintainer of this repository, not neovim.io.
- The license texts of neovim and its bundled libraries are inside the package.
- Translations are on. neovim leaves them out by default, but Debian's package has
  them, so replacing it would lose them.
- The bash and zsh completions from neovim's `contrib` are installed. neovim's own
  install step skips them.
- Built with `dpkg-buildflags` and `hardening=+all`, like Debian's package. This
  adds `_FORTIFY_SOURCE` and full RELRO to neovim's own flags; `-O3` and LTO stay.

## Site

- `dists/<codename>/` holds the signed indexes, with by-hash copies.
  `pool/<codename>/` holds the packages. Their file names come from the package
  fields, because GitHub replaces `~` with `.` in release asset names.
- `<codename>.sources` is the apt source for that Debian release, and
  `debian-neovim.gpg` is the public key. `debian-neovim.sources` is a copy of
  `trixie.sources`, kept because the first instructions used that name.
- `<codename>.version` is the newest version on the site.
- `index.html` has the same install and uninstall commands as the README. Its
  title and texts name the Debian releases and the Neovim versions Debian ships,
  because people search for those. The address in the install commands
  is quoted, because oh-my-zsh escapes special characters when a bare URL is
  pasted. They start with `apt update`, because without package lists `curl`
  cannot be installed and the remaining commands would install Debian's neovim.
- `google4fc461ecab7b6a6d.html` proves to Google Search Console who owns the site.
  It is not a secret and has to stay.

## Security

- A separate GPG key used only for this repository. It is a secret of the
  `github-pages` environment, which only `master` can use, and a single job,
  `pages`, sees it. That job does not run any neovim code.
- The fingerprint of the key is in `publish.yml`, and any other key is refused.
  A replaced key would break `apt update` for everyone already using the
  repository.
- The key does not expire: an expired key would break `apt update` for everyone
  at once. The revocation certificate is kept separately, outside GitHub.
- `master` changes only through pull requests, with no exceptions, and only
  collaborators can open them. Releases are immutable, so published packages
  cannot be swapped.
- Third-party actions are pinned by commit hash, and token permissions are
  minimal.
- Publishing is automatic, with no manual approval. This is a deliberate choice:
  if a neovim release is compromised, it will end up here too.

## Operations

- GitHub disables schedules after 60 days without activity, and the gaps between
  neovim releases can be longer. Every scheduled run re-enables its own workflow
  through the API.
- Failures are reported by GitHub's standard email.
- A bad build is replaced by a rebuild, not by deleting its release.

## Known limits

- GitHub Pages caches each file on its own for ten minutes. During that time
  after a deploy `apt update` can fail with a size or hash mismatch; trying again
  later helps.
- When the same version is published again, `verify` cannot tell a complete old
  copy in the CDN from the new one.
- If the newest release is deleted and the site is deployed before the next
  build, the version is gone from both places. Numbering then starts from 1, and
  the run fails on a used tag.

## Structure

```
.github/workflows/debian-12.yml   schedule and manual run for Debian 12
.github/workflows/debian-13.yml   the same for Debian 13
.github/workflows/build.yml       check, build, test and release
.github/workflows/publish.yml     sign, check, deploy and verify
scripts/check-release.sh          what to build and whether to publish
scripts/build-deb.sh              build one package
scripts/smoke-test.sh             test one package
scripts/test-neovim.sh            neovim's own tests
scripts/build-repo.sh             build and sign the site
scripts/check-repo.sh             check the site before it goes live
scripts/verify-repo.sh            install from the live site
packaging/                        postinst, prerm; ex, view, vimdiff wrappers
tests/check-release.sh            unit tests for check-release.sh
web/index.html                    landing page
web/google4fc461ecab7b6a6d.html   Google Search Console ownership file
README.md                         installation, removal, an "unofficial" notice
docs/maintenance.md               setup and maintenance
```

The logic lives in scripts rather than in YAML, so that builds and tests can be
run locally in Docker.

## What the owner has to provide

- A public GitHub repository with Pages set to deploy from GitHub Actions.
- The signing key, stored as an environment secret, its fingerprint in
  `publish.yml` and the README, and an offline backup with the revocation
  certificate.
- Repository settings: a ruleset for `master`, immutable releases, and pull
  requests limited to collaborators.

The Maintainer field is filled in from the repository owner, with their GitHub
noreply address.
