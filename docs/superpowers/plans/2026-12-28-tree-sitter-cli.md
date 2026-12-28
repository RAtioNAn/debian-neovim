# Plan: tree-sitter-cli as a second package

**Goal:** `sudo apt install tree-sitter-cli` from this repository gives the latest
stable tree-sitter CLI on Debian 12 and 13, amd64 and arm64, and updates arrive
with `apt upgrade`.

**Design:** `docs/superpowers/specs/2026-12-25-apt-repo-design.md`, updated in
task 6.

**Status:** done. `0.27.3-1` was released for both Debian releases on 2026-12-28.

## Why

- `nvim-treesitter` needs tree-sitter CLI 0.26.1 or later, and AstroNvim lists the
  CLI in its requirements. Debian 13 ships 0.22.6, Debian 12 has no package.
- The official binary needs glibc 2.39. Debian 12 has 2.36, so it does not start
  there. Built on Debian 12 from the same source, it does.

## Approach

`tree-sitter-cli` gets its own pipelines, separate from neovim's:
`tree-sitter-cli-debian-12.yml` and `tree-sitter-cli-debian-13.yml`. Each has its
own schedule, runs, releases and `rebuild` switch, like the two neovim has now. A
failure in one does not affect the others.

Two files stay shared:

- `build.yml`, the steps, now called with the name of a package.
- `publish.yml`. GitHub Pages replaces the whole site on every deploy, so each
  deploy has to include both packages.

Rejected:

- **Both packages in the neovim pipelines.** One run would mix two packages, and a
  failed `tree-sitter-cli` would turn neovim's run and badge red.
- **A second repository.** A second key, site and install command for the same
  people.
- **Repackaging the official binary.** Does not work on Debian 12.

## Decisions

- Package `tree-sitter-cli`, command `tree-sitter`, as in Debian. Version
  `0.27.3-1~deb13`. Whoever has Debian's package and this repository gets the new
  one with a regular `apt upgrade`.
- Release tags are `tree-sitter-cli-deb13-0.27.3-1`. The existing `deb13-0.13.0-6`
  tags of neovim keep their form. These releases are created with `--latest=false`,
  so GitHub keeps showing neovim as the latest one.
- Rust comes from Debian: `rustc-web` and `cargo-web`, 1.96 on both releases.
  tree-sitter 0.27.3 needs 1.90. No third-party image is involved.
- `cargo build --release --locked` with Debian's hardening flags for the C parts.
  The tests use the same profile and flags.
- Depends on what `dpkg-shlibdeps` finds. Recommends `gcc | c-compiler`, because
  `tree-sitter build` needs one. Suggests `nodejs`: only `generate` from
  `grammar.js` uses it, and `--js-runtime native` works without it.
- neovim does not depend on this package and is not rebuilt.
- tree-sitter's own test suite is required, like neovim's.

## Measured on 0.27.3 (arm64)

| | Debian 12 | Debian 13 |
| --- | --- | --- |
| Release build, 3 cores | 158 s | 163 s |
| Needs glibc | 2.35 | 2.39 |
| Own test suite | 417 pass | 417 pass |
| Test step, 2.5 cores | 197 s | 242 s |
| `nvim-treesitter` with our neovim | works | works |

- Downloading and generating the test grammars takes 2 to 4 minutes, the tests
  themselves about one.
- Without `nodejs` 27 tests fail on both releases.
- Debian 12 has Node 18, which reads a `.js` file as CommonJS unless a
  `package.json` next to it says otherwise. 24 tests failed on their own ES module
  grammars. With `{"type": "module"}` next to these grammars and in `TMPDIR` all
  tests pass, three runs in a row. Nothing has to be skipped.
- `nvim-treesitter` installed rust, python, json and latex, and neovim parsed with
  all four. latex also goes through `tree-sitter generate`.
- On Debian 13 a regular `apt upgrade` replaces Debian's 0.22.6.

On GitHub's runners, without a release: both packages, both Debian releases, amd64
and arm64, eight green jobs. For tree-sitter-cli the build takes about 2.5 minutes
and its test suite about 3, with 417 tests passed in each job. The neovim packages
have the same files and fields as `0.13.0-6`.

## Tasks

### 1. Make the pipeline work for any package

No change in the neovim package.

- [x] Move `scripts/build-deb.sh`, `scripts/smoke-test.sh`, `packaging/` to
      `packages/neovim/`, and `scripts/test-neovim.sh` to
      `packages/neovim/upstream-tests.sh`.
- [x] `build.yml`: new inputs `package` and `upstream` (`neovim/neovim`). The steps
      call `packages/$PACKAGE/…`. The step `Neovim tests` becomes `Upstream tests`.
- [x] `scripts/tag-prefix.sh PACKAGE DEBIAN` prints how the tags of a package start,
      for `build.yml` and `publish.yml`.
- [x] `keepalive` re-enables the workflow that was started. It takes the file name
      from `GITHUB_WORKFLOW_REF` instead of building it from the Debian version.
- [x] `debian-12.yml` and `debian-13.yml` only pass the new inputs. Their names,
      schedules and badges stay.
- [x] `check-release.sh` stays as it is apart from its texts, which name neovim. Its
      tests already cover the first release of a package.
- [x] Check: the neovim package built from the new layout has the same file list
      and control fields as `0.13.0-6`.

### 2. `packages/tree-sitter-cli/build-deb.sh VERSION COMMIT REVISION OUT_DIR SRC_DIR`

Same arguments as for neovim, runs in `debian:12` or `debian:13`.

- [x] Builds from the commit, checks that `tree-sitter --version` starts with
      `tree-sitter VERSION`, strips the binary.
- [x] Installs the bash, zsh and fish completions made by `tree-sitter complete`.
- [x] Adds the license of tree-sitter and of every linked Rust library. Two have no
      license file in their package (`rquickjs-core`, `wasmparser`): for these it
      writes down the license name and the source address. The build fails if a new
      one without a file appears.
- [x] Packs with `dpkg-gencontrol` and `dpkg-deb`.

### 3. `packages/tree-sitter-cli/smoke-test.sh clean|upgrade VERSION DEB`

- [x] The version matches, and the installed dependencies are enough to start.
- [x] A small grammar in the test goes through `generate --js-runtime native`,
      `build` and `parse`, and the printed tree is the expected one.
- [x] Full RELRO, `_FORTIFY_SOURCE`, bash and zsh completion, license files.
- [x] `upgrade` installs over Debian's package. Debian 12 has none, so there the
      mode says so and passes.
- [x] Nothing is left in `/usr/bin` after removal.

### 4. `packages/tree-sitter-cli/upstream-tests.sh SRC_DIR`

- [x] As an ordinary user, with `nodejs`: `xtask fetch-fixtures`,
      `xtask generate-fixtures`, `cargo test --release --workspace --no-fail-fast`.
- [x] Before that, a `package.json` with `{"type": "module"}` next to every test
      grammar that starts with `export`, and in `TMPDIR`. For Node 18.
- [x] Check: exit code 0 on Debian 12 and 13, and not 0 if a test is broken on
      purpose.

### 5. Site and workflows

- [x] `build-repo.sh`: names, the newest version and the check for both
      architectures work per package. The version files become
      `<codename>.<package>.version`.
- [x] `check-repo.sh` and `verify-repo.sh` check every package.
      `verify-repo.sh BASE_URL PACKAGE=RELEASE…` installs all of them in one
      container, so there are still four `verify` jobs.
- [x] `publish.yml` takes the last three builds of each package.
- [x] `verify-repo.sh` accepts a newer version than it expects. With four
      pipelines another deploy can land while it waits.
- [x] New `tree-sitter-cli-debian-13.yml` (cron `17 7 * * *`) and
      `tree-sitter-cli-debian-12.yml` (cron `47 7 * * *`), an hour after neovim's,
      each with `rebuild` and its own concurrency group.
- [x] Check locally with a throwaway key: a site with both packages, with neovim
      only, and with one architecture missing (must be refused).

### 6. Documentation

- [x] README and the site page: a short section with
      `sudo apt install tree-sitter-cli` and why it is there. The title and the
      first paragraph stay about Neovim.
- [x] `docs/maintenance.md` and the design: the second package, the new paths and
      workflows, what to do if tree-sitter needs a newer Rust than Debian
      has.

### 7. Try it on GitHub without a release

- [x] A temporary branch that runs only the `package` job for both packages, both
      Debian releases and both architectures. Eight green jobs. amd64 is tested
      here for the first time.
- [x] Delete the branch and open the pull request.

### 8. First release, after the merge

- [x] Run the two new workflows by hand, one after the other. Expected:
      `tree-sitter-cli` is built and released, the site serves both packages,
      neovim's pipelines do not run.
- [x] In clean containers of Debian 12 and 13: install both packages from the site,
      then install parsers through `nvim-treesitter`.
- [x] On Debian 13: `apt upgrade` replaces Debian's 0.22.6.

## Review focus

- Neovim's first run after the merge may find no `<codename>.neovim.version` on
  the site. It must publish again without rebuilding neovim.
- Three deploys at once: GitHub keeps one waiting and cancels the older waiting
  one. Nothing is lost, because the last deploy takes all releases, but the
  cancelled run is not green.
- tree-sitter starts to need a newer Rust than Debian has. The build fails, users
  keep the previous version, and neovim is not affected. The way out is the
  official Rust image.
- The tests download about 15 grammars from GitHub. A network error stops the
  release until the next day or until "Re-run failed jobs".
- A new tree-sitter generates parsers that the current neovim cannot load.
  `nvim-treesitter` asks for a format neovim supports, so this affects only those
  who run `tree-sitter generate` by hand.
- A patch for an older line (0.26.14 after 0.27.3) is not built.
