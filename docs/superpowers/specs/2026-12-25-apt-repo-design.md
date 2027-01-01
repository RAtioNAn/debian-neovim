# Neovim apt repository for Debian 12 and 13

Date: 2026-12-25. Status: implemented. Describes the repository as it is now;
`docs/maintenance.md` has the instructions for running it.

## Why

Debian 13 ships neovim 0.10.4 and Debian 12 ships 0.7.2. There is no backport,
and we could not find a free apt repository with a recent version. We need a
public repository from which anyone can install the latest stable neovim with
plain `apt`.

`tree-sitter-cli` was added on 2026-12-28. The `nvim-treesitter` plugin needs 0.26.1
or later, Debian 13 ships 0.22.6, and Debian 12 has no package. The official binary
needs glibc 2.39, so it does not start on Debian 12 with its 2.36.

The repository is for Neovim and the tools around it. `lazygit`, which AstroNvim and
LazyVim open inside the editor, followed on the same day. Debian 13 ships 0.50.0, and
Debian 12 has no package.

`btm`, the process monitor bottom that AstroNvim opens, and `git-delta`, the diff viewer
that `fzf-lua` uses, came next. Debian 13 ships 0.10.2 and 0.18.2, and Debian 12 has
neither. Both projects publish `.deb` files that work on Debian 12 too, but without a
repository, so they do not update themselves.

`neovide`, a window for Neovim on the desktop, was added on 2026-12-29. Debian has no
package. The project publishes Linux builds only for amd64 and without a repository. It
needs Neovim 0.12 or later, so on Debian it is of use only with a newer Neovim like ours.

`fonts-nerd-symbols`, the icons that AstroNvim, LazyVim and many plugins draw, followed on
the same day. Debian 12 and 13 have no package. The one in Debian testing leaves out five
sets of icons, among them the two that AstroNvim uses most.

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

Several packages:

- **Separate pipelines for each package (chosen).** Its own runs, schedule and
  rebuilds. A failure does not turn neovim's run red.
- **All packages in one run per Debian release.** Fewer workflows, but the runs of
  unrelated programs would be mixed.
- **A second repository.** A second key, site and install command for the same
  people.

Publishing is shared either way, because GitHub Pages replaces the whole site on
every deploy.

The Rust compiler:

- **Debian's `rustc-web`, and the official Rust when it is too old (chosen).** Debian
  updates it about once a year, and the programs raise their requirement more often:
  bottom went from 1.85 to 1.95 in June 2026, Debian has 1.96.
- **Only Debian's.** Simpler, but a release could wait for months.
- **Always the official one.** One way for everything, but nothing from Debian even
  while its compiler is good enough.

Skia, the graphics library that becomes a part of Neovide:

- **From source, with Debian's clang 19, `gn` and `ninja` (chosen).** Everything in the
  package is compiled here, with Debian's hardening flags. The sources are fixed by their
  git commits.
- **The compiled one from the `rust-skia` project.** This is what the build does by
  default, and it is about 3 minutes faster. But a large part of the program would be a
  binary that we only download, and the build does not check a signature or checksum.

Icons:

- **A font with only the icons (chosen).** Every other font stays as it is, and programs
  take the missing characters from this one.
- **Complete fonts with icons added.** Nerd Fonts has more than 70. The user would have to
  select one in each program.

## How it works

There is one workflow for each package and Debian release: `debian-12.yml` and
`debian-13.yml` for neovim, `<package>-debian-12.yml` and `<package>-debian-13.yml`
for the others. They run once a day and by hand. Each calls `build.yml` and then, if
there is something to publish, `publish.yml`.

`build.yml`, for one package and one Debian release:

1. **check.** Takes the latest stable upstream release, with a tag like `v0.13.0`,
   `0.13.0` or `v0.70`, and compares it with our own releases and with the version on the
   site.
   Nothing new: stop. The tag is resolved to a commit hash right away, and both
   architectures are then built from that same commit.
2. **package** (amd64 and arm64, native runners, a container of the target Debian
   release; a package without machine code is built once). Builds the package, then runs two sets of tests, both required: smoke
   tests of the package in clean containers, and upstream's own test suite on the
   source tree the package was built from. A failure stops the release, and the site
   keeps serving the previous build.

   **neovim** is built with `make CMAKE_BUILD_TYPE=Release` for the prefix `/usr`, with
   translations and Debian's hardening flags, then packed with `cpack -G DEB`. Smoke
   tests:
   - installation on a clean system, with the expected version;
   - `nvim --headless` runs Lua, loads every treesitter parser in the package, and
     edits and saves a file, also when a manual install has left `/usr/local/lib/nvim`
     behind;
   - messages are translated, and bash and zsh complete `nvim`;
   - the binary and the parsers have full RELRO, and `_FORTIFY_SOURCE` is on;
   - the licenses are in place;
   - installation over Debian's `neovim` and `neovim-runtime`;
   - the recommended packages are installed and stay after `apt-get autoremove`, and
     `:python3` works;
   - all six commands start `nvim`, and no links to it are left after removal;
   - no `rvim` or `rview` link is left from Debian 12's package.

   Its own suites are `unittest`, `oldtest` and `functionaltest`. neovim's CI runs
   them too, but not with Debian's libraries and hardening flags. The container has the
   programs that the tests look for, such as gdb, fish and Neovim's modules for Python and
   Ruby, because without them a test is skipped and nothing fails. Debian has no
   PowerShell and no such modules for Node.js and Perl. Tests that cannot
   pass here for reasons outside the package are listed by name, with the reason, in
   `packages/neovim/upstream-tests.sh`.

   **tree-sitter-cli** is built with `cargo build --release --locked` and Debian's
   `rustc-web`, then packed with `dpkg-deb`. Smoke tests:
   - installation on a clean system and, on Debian 13, over Debian's package;
   - a small grammar goes through `generate`, `build` and `parse` with nothing
     installed besides the package and what `apt` brings with it;
   - bash and zsh complete `tree-sitter`;
   - full RELRO and `_FORTIFY_SOURCE` are on, and the licenses are in place;
   - nothing is left after removal.

   Its own suite is `cargo test --release --workspace`, after downloading and
   generating the grammars it needs. All tests run, none is skipped.

   **lazygit** is built with `go build` from the libraries in its own repository, then
   packed with `dpkg-deb`. Smoke tests:
   - installation on a clean system, where `apt` brings git, and on Debian 13 over
     Debian's package;
   - in a real terminal it stages and commits a file with key presses, then quits;
   - the binary is position-independent with full RELRO, and the licenses are in
     place;
   - nothing is left after removal.

   Its own suite has unit tests and about a thousand integration tests, which drive
   the whole program against real git repositories. We skip none. lazygit itself
   leaves out the few that need a newer git than Debian has.

   **btm** is built with `cargo build --release --locked`, then packed with `dpkg-deb`.
   Smoke tests:
   - installation on a clean system and, on Debian 13, over Debian's package;
   - in a real terminal it shows the processor and the memory, finds a process by its
     name, then quits;
   - the manual page opens, and bash and zsh complete `btm`;
   - full RELRO is on, and the licenses are in place;
   - nothing is left after removal.

   Its own suite is `cargo test --release`. We skip nothing.

   **git-delta** is built the same way. Smoke tests:
   - installation on a clean system, where `apt` brings git and less, and on Debian 13
     over Debian's package, where a changed `themes.gitconfig` is kept;
   - in a real terminal `git diff` shows a change through delta in colour, also side by
     side, and a theme works;
   - bash and zsh complete `delta`;
   - full RELRO and `_FORTIFY_SOURCE` are on, and the licenses are in place;
   - nothing is left after removal.

   Its own suite is `cargo test --release` and the two end-to-end tests from delta's CI,
   which compare its output with git's. We skip nothing.

   **neovide** is built the same way, together with Skia. Smoke tests:
   - installation on a clean system, where `apt` brings Neovim from the live site;
   - every library that the program loads by name belongs to a package it depends on;
   - on a virtual X11 screen it opens a file in a window, and text typed with the keyboard
     is saved;
   - on a virtual Wayland screen the window opens and Neovim answers in it;
   - the menu entry is valid, and the icons have the right sizes;
   - full RELRO and `_FORTIFY_SOURCE` are on, and the licenses are in place;
   - nothing is left after removal.

   Its own suite is `cargo test --release --workspace`. Some tests start Neovim, also from
   the live site. We skip nothing. All tests draw with the processor, so they do not show
   problems of a real graphics card.

   **fonts-nerd-symbols** is built with the project's `font-patcher` and Debian's
   FontForge. Smoke tests:
   - an icon of each of the thirteen sets comes from this font when a program asks for an
     ordinary one, and letters come from the same font as before;
   - in a terminal on a virtual screen, icons look different after the installation, and
     text looks the same;
   - the license of each set is in place;
   - nothing is left after removal.

   The project has no test suite. Its CI adds the icons to four other fonts and checks the
   results, and we do the same with Debian's FontForge. Then `compare-fonts.py` compares
   our two fonts with the official ones: the same characters and widths, and outlines at
   most 3 units of 2048 apart.
3. **release.** Checks that the build made only its own package, in the right version
   and for both architectures. Then puts the `.deb` files in a GitHub release such as
   `deb13-0.13.0-1` or `tree-sitter-cli-deb13-0.27.3-1`. neovim's tags do not name the package,
   because it was the only one at first. The repository page always shows neovim's
   release for Debian 13 as the latest. Runs on `master` only, and so does publishing:
   the site is built from all releases, so one from another branch would reach the users.
4. **keepalive** (scheduled runs only). See Operations.

`publish.yml`, for all Debian releases together:

1. **pages.** Takes the last three builds of each package for each Debian release
   from GitHub Releases, checks again that each release has only its own package, builds
   the indexes and signs them. Checks the result with `apt` before the upload: checksums
   of every index, the signature, that each index entry matches the file it names, the
   offered version and a download of each package for each Debian release and
   architecture.
   Then deploys to GitHub Pages.
2. **verify.** Installs all packages in a clean container of each Debian release, on
   both architectures, from the real address. It first waits up to 15 minutes for
   the CDN to serve a consistent set of files. A newer version than expected is
   fine, because another pipeline may have published in the meantime.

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
- A new upstream version starts at revision 1. A manual rebuild takes the next
  revision. The packages are numbered separately.
- A version lower than the published one is never built.
- The revision continues from the higher of our latest release and the version on
  the site. Releases are immutable, so the tag of a deleted one cannot be used
  again; starting from 1 would fail on every run.

## Package: neovim

- Named `neovim`, with `Conflicts`, `Replaces` and `Provides` on
  `neovim-runtime`.
- `editor`, `vi`, `vim`, `ex`, `view` and `vimdiff` are registered through
  `update-alternatives` with priority 30, as in Debian's package. The scripts
  that come with neovim left a dangling `editor` link after replacing Debian's
  package and took `vim` away from an installed Vim.
- Debian 12's package also registers `rvim` and `rview`. This package has no such
  commands and removes the links left behind.
- The Maintainer field names the maintainer of this repository, not neovim.io.
- The license texts of neovim and all code of other projects in it are inside the package,
  in `third-party/`. For most it is a license file. Some code in neovim's own repository,
  such as cjson or the parts taken from fzy and NetBSD, has the license only in comments.
  The build cuts these out into a `NOTICES` file, and takes only sources that are compiled
  into `nvim`. A new library without a license stops the build.
- Recommends the same packages as Debian's: `python3-pynvim`, one of `xclip`, `xsel` and
  `wl-clipboard`, and `xxd`. Without this, `apt autoremove` removed them after Debian's
  package was replaced. On a clean system they add about 40 MB. If they are missing,
  `apt upgrade` installs them, and `apt-get upgrade` keeps the old version of neovim.
- Translations are on. neovim leaves them out by default, but Debian's package has
  them, so replacing it would lose them.
- The bash and zsh completions from neovim's `contrib` are installed. neovim's own
  install step skips them.
- Built with `dpkg-buildflags` and `hardening=+all`, like Debian's package. This
  adds `_FORTIFY_SOURCE` and full RELRO to neovim's own flags; `-O3` and LTO stay.

## Package: tree-sitter-cli

- The name and the command, `tree-sitter`, are the same as in Debian. Whoever has
  Debian's package gets this one with a regular `apt upgrade`.
- The Rust compiler is described under "Rust programs".
- Built on each Debian release, it needs only that release's glibc. The official
  binary refers to two functions from glibc 2.39, because it is built on a newer
  system.
- Recommends a C compiler, because building a parser needs one. Only suggests
  Node.js: `nvim-treesitter` uses the JavaScript engine built into the tool.
- neovim does not depend on it.

## Package: lazygit

- The name and the command are the same as in Debian. Whoever has Debian's package
  gets this one with a regular `apt upgrade`.
- lazygit 0.69.0 needs Go 1.27, and Debian 12 has 1.23 in backports. Since 1.21 Go
  can fetch another version of itself and checks it against Go's public checksum
  database, so Debian's Go from backports is enough on both releases. The build takes
  the newest patch release of the version in `go.mod`, for its security fixes.
- Built without cgo, like the official binary, so it does not
  depend on the release's glibc.
- Position-independent, with full RELRO. `_FORTIFY_SOURCE` does not apply, because
  there is no C code.
- lazygit can replace its own file, but only in builds marked as official ones, and
  never in `/usr/bin`. It can still remind the user of a new version before our
  package has it.
- Depends on git 2.32 or later, the oldest version it accepts.
- The license texts of Go and of all linked libraries are inside the package. A
  library without one stops the build.
- neovim does not depend on it.

## Package: btm

- The name and the command are the same as in Debian. Whoever has Debian's package gets
  this one with a regular `apt upgrade`. The project's own `.deb` is called `bottom`, and
  `apt` removes it when this one is installed.
- Has the manual page, the completions, the menu entry and the icon that bottom
  provides, and the default features of the official build.

## Package: git-delta

- The name and the command, `delta`, are the same as in Debian and in the project's own
  `.deb`, so this one replaces both.
- `themes.gitconfig` is in `/etc/delta/` with a link from `/usr/share/delta/`, as in
  Debian, because users include it from there. `dpkg` keeps a user's changes in it.
- Its syntaxes and themes come from the `bat` library, which has their licenses in one
  compressed file. The package has it unpacked, as `third-party/bat/ACKNOWLEDGEMENTS`.
- Recommends git and less.

## Package: neovide

- The name and the command are the project's own.
- Depends on Neovim 0.12 or later, the oldest version it accepts. Debian's own is older on
  both releases, so `apt` takes ours.
- X11, Wayland and OpenGL are loaded by name when it starts. `dpkg-shlibdeps` does not see
  them, so `control` lists them by hand, and the smoke tests compare the list with the
  names inside the program.
- Recommends a font with colour emoji. Neovide has a font for text and one for missing
  characters built in. The first is Fira Code with the icons of Nerd Fonts 2.1, so newer
  icons show as boxes. That is why it also recommends `fonts-nerd-symbols`, from the
  version after 0.17.7 on.
- `skia-bindings`, the library that downloads and compiles Skia, asks for it by a tag, and a
  tag can be moved. The build finds the commit that belongs to that version of
  `skia-bindings` in its repository and downloads this one.
- Skia and the libraries inside it are listed in `third-party/SOURCES` with their git
  commits. Their licenses, and those of the fonts and the icons, are in the package. A new
  library without a license file stops the build.
- Not in the install command for the other tools, because it has no use on a server.
- neovim does not depend on it.

## Package: fonts-nerd-symbols

- The name and the places of the files are the same as in Debian testing. Ours is newer
  than 3.4.0 there and older than a future `3.5.1+dfsg`, so after an upgrade of Debian its
  own package takes over once it has caught up.
- `Architecture: all`. One file serves amd64 and arm64.
- Two fonts, `Symbols Nerd Font` and `Symbols Nerd Font Mono` with narrower icons. Neither
  has letters.
- The project's fontconfig file is part of the package. It puts this font before others
  that have different characters in the same places, such as DejaVu Sans.
- `third-party/` has the license of every icon set. The texts of five sets are not in the
  sources of Nerd Fonts, so they are in `packages/fonts-nerd-symbols/licenses/`. A new set
  without a license stops the build.
- Font Logos is "unlicensed" in the list of Nerd Fonts, and Debian leaves it out. Its own
  repository has the Unlicense, which puts it in the public domain.
- Not in the install command for the other tools, because it has no use on a server.

## Rust programs

`tree-sitter-cli`, `btm`, `git-delta` and `neovide` share these rules:

- The compiler is Debian's `rustc-web`, which Debian keeps recent for its browsers: 1.96
  on both releases. The normal `rustc` is too old on both.
- If a library or the program itself needs a newer Rust, or Debian's `cargo` is too old
  to read their files, the build installs the latest official one instead. Its archive has
  to be signed with the key of the Rust project, which is written down in
  `scripts/rust-env.sh` and is the same one that Debian uses for its `rustc` package.
  Another key stops the build.
- The C parts are built with Debian's hardening flags. Rust's defaults already give a
  position-independent executable with full RELRO.
- The license texts of Rust's standard library and of all linked libraries are inside the
  package, in `third-party/<library>/<version>/`, because a program can have two versions
  of one library. A library without one stops the build unless `build-deb.sh` lists it;
  licenses of its test files do not count. `third-party/SOURCES` names every
  linked library with its version, license and source address. delta needs that for
  `ansi_colours` and neovide for `nvim-rs`, which are under the LGPL.

## Site

- `dists/<codename>/` holds the signed indexes, with by-hash copies. `Release` lists only
  SHA256, because `apt` looks for the copy under the strongest hash it finds there.
  `pool/<codename>/` holds the packages. Their file names come from the package
  fields, because GitHub replaces `~` with `.` in release asset names.
- `<codename>.sources` is the apt source for that Debian release, and
  `debian-neovim.gpg` is the public key. `debian-neovim.sources` is a copy of
  `trixie.sources`, kept because the first instructions used that name. The sources leave
  out i386: on systems that have it enabled, for Steam or Wine, every `apt update` would
  say that the repository does not support it.
- `<codename>.<package>.version` is the newest version of a package on the site.
- `index.html` has the same install and uninstall commands as the README. Its
  title and texts name the Debian releases and the Neovim versions Debian ships,
  because people search for those. The address in the install commands
  is quoted, because oh-my-zsh escapes special characters when a bare URL is
  pasted. They start with `apt update`, because without package lists `curl`
  cannot be installed and the remaining commands would install Debian's neovim.
  The key is made readable for everyone, because with a strict `umask` `apt`
  cannot read it, and the last command would install Debian's neovim as well.
- `google4fc461ecab7b6a6d.html` proves to Google Search Console who owns the site.
  It is not a secret and has to stay.

## Security

- A separate GPG key used only for this repository. It is a secret of the
  `github-pages` environment, which only `master` can use, and a single job,
  `pages`, sees it. That job does not run any code from the packages.
- The fingerprint of the key is in `publish.yml`, and any other key is refused.
  A replaced key would break `apt update` for everyone already using the
  repository.
- The key does not expire: an expired key would break `apt update` for everyone
  at once. The revocation certificate is kept separately, outside GitHub.
- `master` changes only through pull requests, with no exceptions, and only
  collaborators can open them. Releases are immutable, so published packages
  cannot be swapped.
- A build runs code of many other projects. One of them could put a second package next
  to its own, such as a false `neovim` in a release of `btm`, and `apt` would offer it to
  everyone. So `release` and `pages`, where that code does not run, accept only the
  package that was built. A compromised program can still harm those who install it.
- Third-party actions are pinned by commit hash, and token permissions are
  minimal.
- Publishing is automatic, with no manual approval. This is a deliberate choice:
  if an upstream release is compromised, it will end up here too.

## Operations

- GitHub disables schedules after 60 days without activity, and the gaps between
  upstream releases can be longer. Every scheduled run re-enables its own workflow
  through the API.
- Failures are reported by GitHub's standard email.
- A bad build is replaced by a rebuild, not by deleting its release.
- A pull request runs the unit tests, shellcheck and actionlint. Otherwise a broken
  script would show up only in the next daily run.
- Every job has a time limit. GitHub's own is six hours, and while a deploy hangs no
  other package can reach the site.

## Known limits

- GitHub Pages caches each file on its own for ten minutes. During that time after a
  deploy `apt update` can still get the old `InRelease` and fail with a size or hash
  mismatch, because the site has by-hash copies only of the current indexes; trying again
  later helps. An old package list does no harm.
- Another installed font can still win for single icons. kitty on Debian 13 shows one icon
  of DejaVu Sans. xterm does not take characters from other fonts at all.
- When the same version is published again, `verify` cannot tell a complete old
  copy in the CDN from the new one.
- GitHub keeps only one deploy waiting. If three meet, the one in the middle is
  cancelled and its run is not green. The last one publishes everything.
- If the newest release is deleted and the site is deployed before the next
  build, the version is gone from both places. Numbering then starts from 1, and
  the run fails on a used tag.

## Structure

```
.github/workflows/debian-12.yml   schedule and manual run for neovim on Debian 12
.github/workflows/debian-13.yml   the same for Debian 13
.github/workflows/<package>-debian-12.yml   the same for the other packages
.github/workflows/<package>-debian-13.yml
.github/workflows/build.yml       check, build, test and release
.github/workflows/publish.yml     sign, check, deploy and verify
.github/workflows/checks.yml      unit tests and linters for a pull request
packages/<package>/build-deb.sh       build one package
packages/<package>/smoke-test.sh      test one package
packages/<package>/upstream-tests.sh  the program's own tests
packages/neovim/packaging/        postinst, prerm; ex, view, vimdiff wrappers
packages/<package>/control        package fields, except for neovim
packages/lazygit/go-env.sh        Go for the build and the tests
packages/neovide/skia-env.sh      Skia for the build and the tests
packages/fonts-nerd-symbols/compare-fonts.py  our fonts against the official ones
packages/fonts-nerd-symbols/licenses/         texts that Nerd Fonts does not have
scripts/rust-env.sh               Rust for the build and the tests
scripts/rust-licenses.sh          licenses of the linked Rust libraries
scripts/pack-deb.sh               make a .deb, except for neovim
scripts/check-release.sh          what to build and whether to publish
scripts/check-debs.sh             a release has only the package it was built for
scripts/tag-prefix.sh             how the release tags of a package start
scripts/build-repo.sh             build and sign the site
scripts/check-repo.sh             check the site before it goes live
scripts/verify-repo.sh            install from the live site, also in neovide's tests
tests/check-release.sh            unit tests for check-release.sh
tests/check-debs.sh               unit tests for check-debs.sh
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
