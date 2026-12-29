# Plan: icons from Nerd Fonts

**Goal:** `sudo apt install fonts-nerd-symbols` from this repository gives the icons that
AstroNvim, LazyVim and many plugins draw, on Debian 12 and 13, and updates arrive with
`apt upgrade`.

**Design:** `docs/superpowers/specs/2026-12-25-apt-repo-design.md`, updated in task 6.

**Status:** done. `3.5.1-1` was released for both Debian releases on 2026-12-29.

## Why

[Nerd Fonts](https://www.nerdfonts.com/) collects about 10,000 icons in one font. The
latest release is 3.5.1.

- AstroNvim names a Nerd Font first in its requirements. Without one its icons are empty
  boxes.
- Debian 12 and 13 have no package. Users download an archive and never update it.
- Debian testing has had `fonts-nerd-symbols` since 2026, version 3.4.0. It leaves out
  five of the thirteen icon sets, among them Font Awesome and Material Design, the two that
  AstroNvim uses most. It recommends other packages for three of the five, and Debian 12
  and 13 do not have those either.
- The font inside Neovide has the icons of version 2.1, so newer ones are missing there
  too.

It is for the computer with the screen. A server that is used over SSH does not need it.

## Approach

As before, the package has its own pipelines: `fonts-nerd-symbols-debian-12.yml` and
`fonts-nerd-symbols-debian-13.yml`.

What to package:

- **Only the icons, "Symbols Nerd Font" (chosen).** Every other font stays as it is, and
  programs take the missing characters from this one. 2.4 MB.
- **Complete patched fonts,** such as JetBrains Mono with icons. There are more than 70 of
  them, and the user would have to select one in each program.

How to build it:

- **From the project's sources, with Debian's FontForge (chosen).** The project's own
  script puts the icon sets together in 40 seconds.
- **The ready-made archive.** It is almost the same file, but not built here, unlike
  everything else in this repository.

## Decisions

- Package `fonts-nerd-symbols`, the same name and the same places for the files as in
  Debian. Version `3.5.1-1~deb13`, tag `fonts-nerd-symbols-deb13-3.5.1-1`, releases with
  `--latest=false`.
- It is newer than Debian testing's 3.4.0 and older than a future `3.5.1+dfsg`, so after an
  upgrade of Debian its own package takes over when it has caught up.
- `Architecture: all`: one file for amd64 and arm64. This is new here, see task 2.
- All thirteen icon sets. Debian leaves out Font Logos, because Nerd Fonts lists it as
  "Unlicensed". Its own repository has the Unlicense, which puts it in the public domain.
- Two fonts, as in the official archive: `Symbols Nerd Font` and `Symbols Nerd Font Mono`
  with narrower icons.
- The project's fontconfig file is a part of the package, unchanged. Without it some icons
  come from DejaVu Sans, which has other characters in the same places.
- Licenses of all thirteen sets. Five come without a text in the sources of Nerd Fonts:
  Devicons, Font Awesome Extension, Font Logos, IEC Power Symbols and Seti-UI. We keep the
  texts from their own projects in `packages/fonts-nerd-symbols/licenses/`.
- `neovide` recommends the font from its next version on. It is not rebuilt for that, and
  neither is any other package.

## Measured (arm64)

| | Debian 12 | Debian 13 |
| --- | --- | --- |
| FontForge from Debian | 20230101 | 20230101 |
| Build of both fonts, 3 cores | 43 s | 37 s |
| The project's own checks, 2 cores | pass, 49 s | pass, 36 s |

- Both releases give the same files, byte for byte.
- Compared with the official 3.5.1: the same 10,624 characters with the same widths. The
  outlines are at most 2.6 units of 2048 apart.
- Trial packages install, both fonts are found, and nothing is left after removal. `apt`'s
  index for amd64 and the one for arm64 both list an `all` package.
- Letters and digits are not in the font, so text stays as it was. Checked with fontconfig
  and in Firefox. On web pages that ask for a font that is not installed, Firefox now
  shows icons too.
- `check-release.sh` picks 3.5.1.

Icons with the package, on both releases:

| Program | Before | With the package |
| --- | --- | --- |
| Neovide | Material Design icons missing | all |
| xfce4-terminal | boxes | all |
| GNOME Terminal, only with AstroNvim | not tried | all |
| Alacritty | boxes | all |
| Konsole | boxes | all |
| kitty on Debian 12 | boxes | all |
| kitty on Debian 13, with icons of its own | all but one | all but one |
| xterm | boxes | boxes |

xterm does not take missing characters from other fonts. The README will say so.

On GitHub's amd64 runners the build takes 66 s, the smoke tests 31 s and the project's
checks up to 92 s. The files differ a little from those built on arm64, because the
processors round differently. Both pass the comparison with the official fonts.

## Tasks

### 1. `packages/fonts-nerd-symbols/build-deb.sh`

- [x] Fetch the commit without the ready-made fonts: the whole repository has several GB,
      the needed part 45 MB.
- [x] Build both fonts with the project's `font-patcher` and its settings for this font.
- [x] `control`, the fontconfig file and its link in `/etc/fonts/conf.d`.
- [x] Licenses, and `SOURCES` with the address and license of each set. A set without a
      license text stops the build.

### 2. Packages for all architectures

- [x] `build.yml`: an input that replaces the two build jobs with one.
- [x] `build-repo.sh`: a package may have one `all` file in place of amd64 and arm64. A
      missing architecture of the other packages still stops it.
- [x] `verify-repo.sh`: it runs every command of a package, and stops when there is none.
      Allow packages without commands.

### 3. `packages/fonts-nerd-symbols/smoke-test.sh`

- [x] An icon from each of the thirteen sets comes from this font when a program asks for
      `monospace`. Letters come from the same font as before.
- [x] In xfce4-terminal on a virtual screen, the line with icons looks different after the
      installation, the line with text the same.
- [x] Programs look for icons in this font before DejaVu Sans, which needs the fontconfig
      file.
- [x] Licenses are in place, and nothing is left after removal.
- [x] `upgrade`: Debian 12 and 13 have no such package, so it only says so.

### 4. `packages/fonts-nerd-symbols/upstream-tests.sh`

- [x] The steps of the project's own `font-patcher.yml`, with Debian's FontForge: it adds
      the icons to Hack, Cascadia Code and Ubuntu Mono and checks the results. They need a
      UTF-8 locale.
- [x] Our fonts have the same characters and widths as the official ones, and outlines
      within three units.
- [x] A font broken on purpose fails the step.

### 5. Workflows and site

- [x] Two workflows, at 12:17 and 12:47 UTC. `fonts-nerd-symbols` in `PACKAGES` in
      `publish.yml`.
- [x] Check with a throwaway key: a site with seven packages, and a missing architecture of
      another package, which has to be refused.

### 6. Docs

- [x] README and the site page: the font next to Neovide, in the part for the desktop, with
      `sudo apt install fonts-nerd-symbols`. It replaces the advice to download a font. The
      look of the page stays.
- [x] `Recommends: fonts-nerd-symbols` in neovide's `control`.
- [x] `docs/maintenance.md` and the design.
- [x] Mark the first release as done in the plan of neovide.

### 7. Trial and pull request

- [x] A temporary branch on GitHub that only builds and tests: 2 jobs, no release. Then
      delete the branch.
- [x] AstroNvim shows its icons in Neovide and in a terminal.
- [x] Open the pull request.

### 8. First release

After approval of the merge.

- [x] Run both workflows.
- [x] Check from the live site in clean containers.

## Risks

- **The project's checks are few.** They test the script on three other fonts, not this
  one. The comparison with the official font closes that gap.
- **A new icon set.** The build stops until we add its license.
- **A newer FontForge.** The project tests with the version that Debian has, among others.
  If it drops it, the release fails and users keep the previous version.
- **Icons of other fonts in the same places.** Another installed font can still win for
  single icons, as DejaVu Sans does in kitty on Debian 13.
