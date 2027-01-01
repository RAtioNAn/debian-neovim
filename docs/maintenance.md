# Maintenance

## One-time setup

1. In Settings → Pages, set the source to "GitHub Actions".
2. Create a signing key used only for this repository:

   ```bash
   gpg --batch --passphrase '' --quick-generate-key debian-neovim ed25519 sign never
   ```

3. Store it as a secret of the `github-pages` environment:

   ```bash
   gpg --armor --export-secret-keys debian-neovim | gh secret set SIGNING_KEY --env github-pages
   ```

4. Put its fingerprint in `SIGNING_KEY_FINGERPRINT` in `publish.yml` and in
   `README.md`. A different key is refused: everyone who already uses the
   repository would have to install the new one by hand.
5. Keep a backup of the key and its revocation certificate (in
   `~/.gnupg/openpgp-revocs.d/`) offline.
6. Protect the repository in its settings:
   - a ruleset for `master`: changes only through pull requests, no force pushes, no
     deletion, and nobody can bypass it;
   - immutable releases, so that published packages cannot be swapped;
   - only collaborators can open pull requests;
   - only `master` can deploy to the `github-pages` environment, which holds the key.

## Workflows

Each package has its own workflow for each Debian release:

| | Debian 13 | Debian 12 |
| --- | --- | --- |
| `neovim` | `debian-13.yml` | `debian-12.yml` |
| `tree-sitter-cli` | `tree-sitter-cli-debian-13.yml` | `tree-sitter-cli-debian-12.yml` |
| `lazygit` | `lazygit-debian-13.yml` | `lazygit-debian-12.yml` |
| `btm` (bottom) | `btm-debian-13.yml` | `btm-debian-12.yml` |
| `git-delta` (delta) | `git-delta-debian-13.yml` | `git-delta-debian-12.yml` |
| `neovide` | `neovide-debian-13.yml` | `neovide-debian-12.yml` |
| `fonts-nerd-symbols` | `fonts-nerd-symbols-debian-13.yml` | `fonts-nerd-symbols-debian-12.yml` |

- They run daily and are independent: each checks for a new upstream release,
  builds it, runs the smoke tests and the program's own test suite, and creates its
  own GitHub release (`deb13-0.13.0-1`, `tree-sitter-cli-deb13-0.27.3-1`). To
  rebuild the current version with a new package revision, run one by hand with
  `rebuild` enabled.
- Only a run on `master` releases and publishes. On another branch it only builds and
  tests, so with `rebuild` enabled it is the way to try a change before the merge.
- `checks.yml` runs on every pull request: the unit tests in `tests/`, shellcheck and
  actionlint. It builds no package, and GitHub lets you merge even when it fails.
- `build.yml` holds the steps they share. What differs between the packages is in
  `packages/<package>/`.
- `publish.yml` signs and deploys the site with the last builds of all packages.
  Every workflow calls it; run it by hand after changing `web/index.html`. When
  three deploys meet, GitHub cancels the one in the middle. Nothing is lost: the
  last one takes all releases.

To replace a bad build, rebuild it instead of deleting its release. The tag of a
deleted release can never be used again. The next run skips past it only while
the site still serves that build, and the site drops it on the next deploy.

To drop a Debian release, delete its workflows and its badge in `README.md`, and say
there and in `web/index.html` that it gets no new versions. Keep its GitHub releases,
and keep it in `DEBIAN_RELEASES` in `publish.yml`: the site then still serves the last
builds. Remove it from `DEBIAN_RELEASES` only after its LTS ends, because then its files
disappear from the site, and `apt update` fails for everyone who is still on it. Debian
12 has LTS until 30 June 2028.

To add one, copy the workflows and add the release to `DEBIAN_RELEASES` and to
`codenames` in `scripts/build-repo.sh`. Then check the compilers. `scripts/rust-env.sh`
installs `rustc-web` and `cargo-web`, `scripts/rust-licenses.sh` takes the license of
Rust's standard library from `libstd-rust-web-dev`, and `packages/neovide/skia-env.sh`
installs `clang-19`. In December 2026 Debian 14 had none of them, only `rustc`, `cargo`
and `clang-21` or later. Last, change the Debian release in `LATEST` in `build.yml`: its
neovim is the one that the repository page shows as the latest.

In both cases update the texts in `README.md` and `web/index.html`. They name the
Debian releases and the versions each one ships.

To add a package, create `packages/<package>/` with `build-deb.sh`, `smoke-test.sh`
and `upstream-tests.sh`, copy the workflows, and add it to `PACKAGES` in
`publish.yml`. `scripts/pack-deb.sh` makes the `.deb`. A package without machine code has
`Architecture: all` in its `control` and `all: true` in its workflows, and is built once
for both architectures. For a Rust program
`scripts/rust-env.sh` prepares the compiler and `scripts/rust-licenses.sh` collects the
licenses.

## When upstream's tests stop a release

Nothing is published, and the site keeps the previous build. The failed tests are
listed at the end of the "upstream tests" step.

- To rule out a random failure, use "Re-run failed jobs".
- If the package is at fault, fix it.
- If the test cannot pass in our container, skip it by its full name and write down
  the reason. neovim has a list for this in `packages/neovim/upstream-tests.sh`.
  The others skip nothing so far. `cargo test` takes `-- --skip NAME`, and
  `go test` takes `-skip NAME`.

## When neovim does not build

- **"has no license file" or "has no license".** Neovim has a new library, or a license
  moved. Find it in the sources and add it in `packages/neovim/build-deb.sh`, as the one of
  Unicode inside tree-sitter.
- **"license of … is missing" in the smoke tests.** Neovim no longer has that library.
  Remove it from the list in `packages/neovim/smoke-test.sh`.

## When tree-sitter-cli, btm, git-delta or neovide does not build

- **It needs a newer Rust than Debian has.** Nothing to do: the build installs the
  official Rust and says so in its log. Debian updates `rustc-web` for its browsers,
  about once a year.
- **"is not signed with the key of the Rust project".** Run the workflow again. If it
  stays, look for an announcement on https://blog.rust-lang.org before you change the
  key in `scripts/rust-env.sh`.
- **"has no license file".** A new library came without one. Check its license and add
  its name to the call of `rust-licenses.sh` in the package's `build-deb.sh`.
- **An error about `acknowledgements.bin`, for git-delta.** `bat` changed how it keeps the
  licenses of its syntaxes and themes. Look at `get_acknowledgements` in its
  `src/assets.rs` and change `packages/git-delta/build-deb.sh`.

For neovide also:

- **Skia does not compile.** It may need a newer clang than 19, which is the newest one
  that Debian 12 and 13 both have. Look in backports first and change the version in
  `packages/neovide/skia-env.sh`.
- **Skia cannot be fetched.** It comes from `codeload.github.com`, its libraries from
  `googlesource.com`. Try again later.
- **"no commit of Skia" or "no longer names the version of Skia".** `skia-bindings` changed
  how it finds Skia. Look at `[package.metadata]` in its `Cargo.toml` and at the `skia`
  submodule in https://github.com/rust-skia/rust-skia, then change the same part of
  `packages/neovide/build-deb.sh`.
- **"in Skia has no license file" or "no source of".** Skia uses a new library. Find its
  license and add it in `packages/neovide/build-deb.sh`.
- **"no dependency on" in the smoke tests.** Neovide loads one more library by name. Add
  its package to `packages/neovide/control`.
- **"not ready after" in a test.** The tests install Neovim from the live site and wait up
  to 15 minutes for it. In a fork, release neovim first.

## When lazygit does not build

- **Debian 12 has no backports any more.** `apt` then reports that the repository has
  no Release file. Use `archive.debian.org` in `packages/lazygit/go-env.sh`, or take
  Go from the official `golang` image for the same Debian release.
- **Go cannot be fetched.** It comes from `proxy.golang.org`. Try again later.
- **"has no license file".** A new library came without one. Check its license and
  make an exception in `packages/lazygit/build-deb.sh`, as `tree-sitter-cli` does.
- **It needs a newer git than Debian 12 has.** The smoke tests stop the release. The
  site keeps the last version that works.

## When fonts-nerd-symbols does not build

- **"no license for the icon set".** Nerd Fonts has a new set. Check its license and add it
  in `packages/fonts-nerd-symbols/build-deb.sh`. If the sources of Nerd Fonts do not have
  the text, put it in `packages/fonts-nerd-symbols/licenses/`.
- **"icon sets expected".** Nerd Fonts dropped a set. Remove it from the same list.
- **"characters look different" in the tests.** The official font was made with another
  version of FontForge than Debian's. If the icons look right and are only a little further
  apart, raise `LIMIT` in `packages/fonts-nerd-symbols/compare-fonts.py`.
- **"icon … comes from" in the smoke tests.** Nerd Fonts moved or dropped that icon. Take
  another one of the same set.

## Local builds

The scripts run in a plain Debian container of the target release. For the other
packages the directory, the version, the commit and the name of the `.deb` are
different, the rest is the same:

```bash
docker run --rm -e MAINTAINER="Me <me@example.com>" -v src:/src -v "$PWD:/w" -w /w debian:13 \
  packages/neovim/build-deb.sh 0.13.0 16d7f0183c8213197910de9c444f7e918d30cf30 1 out /src
docker run --rm -v "$PWD:/w" -w /w debian:13 \
  sh -c 'packages/neovim/smoke-test.sh clean 0.13.0 out/Neovim_0.13.0-1~deb13_*.deb'
docker run --rm --init --network host -v src:/src -v "$PWD:/w" -w /w debian:13 \
  packages/neovim/upstream-tests.sh /src
docker volume rm src
```

Write the name of the `.deb` with the version and the Debian release. `out` keeps earlier
builds, and the smoke test takes the first file it gets, so with `out/*.deb` it can test
another package.

The tests of neovide also need `-e SITE=https://rationan.github.io/debian-neovim`, the
address to install Neovim from.
