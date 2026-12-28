# Plan: bottom and git-delta

**Goal:** `sudo apt install btm git-delta` from this repository gives the latest
stable bottom and delta on Debian 12 and 13, amd64 and arm64, and updates arrive with
`apt upgrade`.

**Design:** `docs/superpowers/specs/2026-12-25-apt-repo-design.md`, updated in
task 7.

**Status:** done. `btm` `0.16.1-1` and `git-delta` `0.25.0-1` were released for both Debian
releases on 2026-12-28.

## Why

| | What it is for | Debian 13 | Debian 12 | Latest |
| --- | --- | --- | --- | --- |
| [bottom](https://github.com/ClementTsang/bottom) | process monitor, AstroNvim opens it inside the editor | 0.10.2 | none | 0.16.1 |
| [delta](https://github.com/dandavison/delta) | coloured diffs, `fzf-lua` uses it by itself, lazygit can | 0.18.2 | none | 0.25.0 |

Both projects also publish `.deb` files, and these work on Debian 12. But there is no
apt repository behind them, so they do not update themselves. That is what this
repository adds, together with a build from source.

## Approach

As before, each package has its own pipelines: `btm-debian-12.yml`,
`btm-debian-13.yml`, `git-delta-debian-12.yml` and `git-delta-debian-13.yml`.

Both are written in Rust, like `tree-sitter-cli`. Copying its scripts twice would
leave three copies of the same code, so the common parts move to `scripts/` first:
the compiler, the licenses of linked libraries and the packing.

The compiler is the main risk. bottom 0.16.1 needs Rust 1.95, and Debian has 1.96
from May. Rust itself is at 1.101. Debian updates its `rustc-web` about once a year,
bottom went from 1.85 to 1.95 in one step this June.

- **Debian's Rust, and the official one when Debian's is too old (chosen).** The
  official archive is signed. The script accepts only the key that Debian keeps in
  its own `rustc` sources. Without this, a package would stay on an old version for
  months.
- **Only Debian's Rust.** Simpler, but then a release waits for Debian.
- **Always the official Rust.** One way for everything, but nothing from Debian
  while Debian's compiler is good enough.

## Decisions

- Package `btm` with the command `btm`, and package `git-delta` with the command
  `delta`: the names in Debian. bottom's own `.deb` is called `bottom` and declares a
  conflict with `btm`, so apt replaces one with the other.
- Versions `0.16.1-1~deb13` and `0.25.0-1~deb13`, tags `btm-deb13-0.16.1-1` and
  `git-delta-deb13-0.25.0-1`, releases with `--latest=false`.
- Default features of both programs, as in the official builds.
- `btm` contains the manual page, the completions, the menu entry and the icon that
  bottom provides.
- `git-delta` contains the completions and `themes.gitconfig`. The file stays in
  `/etc/delta/` with a link from `/usr/share/delta/`, as in Debian, because users
  include it from there in their git configuration.
- `git-delta` recommends `git` and `less`.
- delta links `ansi_colours`, which is under the LGPL. Next to the license texts the
  packages list every linked library with its version, license and source address.
- The projects' own tests are required, like for the other packages.
- neovim, `tree-sitter-cli` and lazygit are not rebuilt.

## Measured (arm64)

| | Debian 12 | Debian 13 |
| --- | --- | --- |
| Rust from Debian | 1.96.0 | 1.96.0 |
| bottom: build, 3 cores | 103 s | 104 s |
| delta: build, 3 cores | 207 s | 208 s |
| Needs glibc | 2.34 | 2.39 |
| bottom: own tests, with building them | 378 pass, 91 s | 378 pass, 96 s |
| delta: own tests, with building them | 693 pass, 36 s | 693 pass, 35 s |

- Four runs on each release gave the same result. We skip nothing. The authors
  switched off 3 tests in bottom and 8 in delta.
- delta's end-to-end test compares 130,000 lines of git output, with no difference.
- Started from the build in a real terminal, `btm` shows all its panels and quits with
  `q`. `delta` works as git's pager, also side by side.
- Both binaries are position-independent, with full RELRO and `_FORTIFY_SOURCE` in
  their C parts.
- One linked library has no license file: `smashquote` in delta. It goes on the list
  of exceptions with its license and address, as in `tree-sitter-cli`.
- The official Rust 1.101 on Debian 12: downloaded, checked and installed in 23 s. A
  changed archive is refused.

## Results

- With the shared scripts, the files in `tree-sitter-cli` and lazygit are the same
  byte for byte as in the released arm64 packages. Only the list of libraries is new.
- On Debian 13 `apt upgrade` replaces 0.10.2 and 0.18.2. On Debian 12 the packages
  replace the projects' own `.deb` files.
- `<Leader>tt` in AstroNvim opens bottom, and the previews of `fzf-lua` come from delta
  without any setup. lazygit uses delta once it is set as the pager.
- A broken unit test fails the step for both programs, and so does a difference in
  delta's end-to-end test.
- The official Rust is used when a crate asks for a newer one than Debian has. A changed
  archive and another key stop the build. None of the three packages needs it now.
- On GitHub's runners, without a release: 16 green builds, 3 to 9 minutes each. On amd64
  there are more tests: 414 pass in bottom and 698 in delta.

## Tasks

### 1. Shared scripts for Rust packages

No change in the `tree-sitter-cli` and lazygit packages.

- [x] `scripts/rust-env.sh`, sourced in the source directory: installs `cargo-web` and
      `rustc-web`, sets the hardening flags. If a crate in `Cargo.lock` needs a newer
      Rust, installs the official one after checking its signature.
- [x] `scripts/rust-licenses.sh PACKAGE DOC_DIR [CRATE...]`: license texts and the list
      of linked libraries. `CRATE` are the known ones without a license file. Fails on
      any other.
- [x] `scripts/pack-deb.sh ROOT CONTROL VERSION OUT_DIR`: changelog, dependencies,
      checksums and `dpkg-deb`.
- [x] `tree-sitter-cli` uses all three, lazygit uses `pack-deb.sh`.
- [x] Check: both packages have the same files and fields as the released ones, apart
      from the new list of libraries. The official Rust is used when Debian's is made
      to look too old, and a wrong signature stops the build.

### 2. Release tags without `v`

bottom and delta use tags like `0.16.1`. The pipeline knows only `v0.13.0`.

- [x] `check-release.sh` accepts both forms, with new cases in its tests.
- [x] `build.yml` finds the commit by the tag that upstream really has.
- [x] Check: bottom's nightly builds are not picked.

### 3. `packages/btm/`

- [x] `build-deb.sh`: builds from the commit and checks the version.
- [x] `smoke-test.sh clean|upgrade`: `btm` starts in a real terminal, shows the
      processor and the processes, and quits with `q`. Manual page, completions,
      hardening, licenses. Nothing is left after removal.
- [x] `upstream-tests.sh`: `cargo test --release --locked` as an ordinary user.

### 4. `packages/git-delta/`

- [x] `build-deb.sh`: builds from the commit and checks the version.
- [x] `smoke-test.sh clean|upgrade`: as git's pager, `delta` prints a coloured diff of a
      changed file, side by side as well. A theme from `themes.gitconfig` works.
      Completions, hardening, licenses. Nothing is left after removal.
- [x] `upgrade` also checks that a changed `/etc/delta/themes.gitconfig` is kept.
- [x] `upstream-tests.sh`: `cargo test --release --locked`, then the two end-to-end
      tests that delta's CI runs.

### 5. Workflows

- [x] Four new workflows: `btm` at 9:17 and 9:47, `git-delta` at 10:17 and 10:47 UTC.
- [x] `publish.yml`: add both to `PACKAGES`.
- [x] Check with a throwaway key: a site with five packages, and a missing
      architecture, which has to be refused.

### 6. Tests are not empty

- [x] For each package, a test broken on purpose fails the step.

### 7. Docs

- [x] README and the site page: both tools in "Tools for Neovim", one command,
      `sudo apt install tree-sitter-cli lazygit btm git-delta`. Design stays.
- [x] `docs/maintenance.md`: the new workflows, the shared scripts, and what happens
      when Debian's Rust is too old.
- [x] The design: both packages and the choice of the compiler.
- [x] Mark the first release as done in the lazygit plan.

### 8. Trial and pull request

- [x] A temporary branch on GitHub that only runs the `package` job for `btm`,
      `git-delta`, `tree-sitter-cli` and lazygit: 16 jobs, no release. Then delete the
      branch.
- [x] In our neovim: `<Leader>tt` in AstroNvim opens bottom, and `fzf-lua` shows a git
      diff through delta. lazygit does too.
- [x] Open the pull request.

### 9. First release

After approval of the merge.

- [x] Run the workflows of `btm`, wait, then those of `git-delta`. Three deploys at once
      would cancel the one in the middle.
- [x] Check from the live site in clean containers: all five packages install and
      start, and `apt upgrade` replaces Debian's versions on Debian 13.

## Risks

- **delta's tests differ by architecture.** Some of them are switched off on arm64
  Linux and run only on amd64.
- **Ten pipelines share one site.** Schedules are 30 minutes apart. A cancelled deploy
  loses nothing, because the last one publishes everything.
- **Size of the site.** With three builds of five packages it is about 350 MB. GitHub
  Pages allows 1 GB.
- **The official Rust comes from outside Debian.** It is used only when nothing else
  works, and its signature is checked.
