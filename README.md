# debian-neovim

[![Debian 13](https://github.com/RAtioNAn/debian-neovim/actions/workflows/debian-13.yml/badge.svg)](https://github.com/RAtioNAn/debian-neovim/actions/workflows/debian-13.yml)
[![Debian 12](https://github.com/RAtioNAn/debian-neovim/actions/workflows/debian-12.yml/badge.svg)](https://github.com/RAtioNAn/debian-neovim/actions/workflows/debian-12.yml)
[![amd64](https://img.shields.io/badge/arch-amd64-0969da?labelColor=333a41)](https://github.com/RAtioNAn/debian-neovim/releases)
[![arm64](https://img.shields.io/badge/arch-arm64-0969da?labelColor=333a41)](https://github.com/RAtioNAn/debian-neovim/releases)

New NeoVim releases for Debian Stable.

An unofficial apt repository with the latest stable [Neovim](https://neovim.io)
for Debian 12 (bookworm) and 13 (trixie), amd64 and arm64. Packages are built
from source by [GitHub Actions](.github/workflows), usually within a day of the
upstream release. This project is not affiliated with Neovim or Debian.

A build is released only after it passes smoke tests and
[Neovim's own test suite](https://github.com/neovim/neovim/tree/master/test) on
the Debian release and architecture it is for. The few tests that we turn off,
and why, are listed in
[`packages/neovim/upstream-tests.sh`](packages/neovim/upstream-tests.sh). The test
suite itself skips some more, such as those for Windows or PowerShell.

The repository also has [tools for Neovim](#tools-for-neovim): the tree-sitter CLI,
lazygit, bottom and delta. For a desktop there are
[Neovide](#neovim-in-its-own-window) and the [icons of Nerd Fonts](#icons).

## Install

```bash
sudo apt update
sudo apt install ca-certificates curl
sudo curl -fsSLo /etc/apt/keyrings/debian-neovim.gpg https://rationan.github.io/debian-neovim/debian-neovim.gpg
sudo chmod a+r /etc/apt/keyrings/debian-neovim.gpg
sudo curl -fsSLo /etc/apt/sources.list.d/debian-neovim.sources "https://rationan.github.io/debian-neovim/$(. /etc/os-release && echo $VERSION_CODENAME).sources"
sudo apt update
sudo apt install neovim
```

If Neovim from Debian is already installed, the last command replaces it and
removes `neovim-runtime`, whose files are part of this package. `apt upgrade`
alone keeps Debian's version, because it never removes packages. Later updates
arrive with a regular `apt upgrade`. `apt-get upgrade` can keep an old version, because
it never installs additional packages.

Check the result with `nvim --version`. If it shows an old version, one of the commands
above failed, and `apt` installed Neovim from Debian. Only Debian 12 and 13 are supported.

As with Debian's Neovim, `apt` also installs `python3-pynvim` for plugins in Python,
`xclip` for the system clipboard, and `xxd`. If you do not need them, for example on a
server, use `sudo apt install --no-install-recommends neovim`.

After you upgrade Debian 12 to 13, run the second `curl` command again, then
`sudo apt update` and `sudo apt upgrade`.

Signing key fingerprint:
`57F5 A8DB 4FE1 955F 6244 A47C 3F4C 8658 AA36 FA70`

To compare it with the key you downloaded, use `gpg` from the package of the same name:

```bash
gpg --show-keys --with-fingerprint /etc/apt/keyrings/debian-neovim.gpg
```

## Tools for Neovim

Four more packages, for Neovim plugins and distributions. After the steps above,
install all of them or only the ones you need:

```bash
sudo apt install tree-sitter-cli lazygit btm git-delta
```

- **[tree-sitter CLI](https://github.com/tree-sitter/tree-sitter)**: the
  [`nvim-treesitter`](https://github.com/nvim-treesitter/nvim-treesitter) plugin,
  which AstroNvim and LazyVim use, installs its parsers with version 0.26.1 or later.
  Debian 13 ships 0.22.6, Debian 12 has no package, and the official binary does not
  start on Debian 12.
- **[lazygit](https://github.com/jesseduffield/lazygit)**: a terminal interface for
  git, which AstroNvim and LazyVim open inside the editor. Debian 13 ships 0.50.0,
  Debian 12 has no package.
- **[bottom](https://github.com/ClementTsang/bottom)**: a process and system monitor,
  which AstroNvim opens inside the editor. The package and the command are called
  `btm`. Debian 13 ships 0.10.2, Debian 12 has no package.
- **[delta](https://github.com/dandavison/delta)**: colours diffs.
  [`fzf-lua`](https://github.com/ibhagwan/fzf-lua) uses it for its previews by itself,
  git and lazygit once you set it as their pager. The package is called `git-delta`, the
  command `delta`. Debian 13 ships 0.18.2, Debian 12 has no package.

They are built from source, tested with their own test suites and updated the same
way as Neovim. If one of them is installed from Debian, a regular `apt upgrade`
replaces it.

## Neovim in its own window

[Neovide](https://github.com/neovide/neovide) shows Neovim in a window of its own, with
smooth scrolling and an animated cursor. It is for a computer with a desktop, X11 or
Wayland:

```bash
sudo apt install neovide
```

Debian has no package, and the project itself publishes Linux builds only for amd64. This
one is for amd64 and arm64, built from source together with Skia, the library that draws
the window. It needs Neovim 0.12 or later, so `apt` installs Neovim from this repository
too.

## Icons

AstroNvim, LazyVim and many plugins draw icons from
[Nerd Fonts](https://github.com/ryanoasis/nerd-fonts). Without them you see boxes, in
Neovide too, because the font inside it has an old set. This package has all of them:

```bash
sudo apt install fonts-nerd-symbols
```

Your font stays the same and there is nothing to choose: programs take only the icons from
this one. Restart the terminal after the installation.

- Install it on the computer with the screen. A server that you use over SSH does not need
  it.
- It works in GNOME Terminal, Xfce Terminal, Konsole, Alacritty and kitty. xterm does not
  take icons from another font.
- Debian 12 and 13 have no package. This one is built from source and compared with the
  official font.

## Older versions

The repository keeps the last three builds of each package. They can all be of the same
upstream version: the number after the dash is the build, so `0.13.0-5` and `0.13.0-6`
are both Neovim 0.13.0.

```bash
apt list -a neovim
sudo apt install neovim=<version>
```

## If something goes wrong

- **`apt update` says `File has unexpected size` or `Hash Sum mismatch`.** A new version
  was published a moment ago. Try again in ten minutes.
- **Something else.** Open an [issue](https://github.com/RAtioNAn/debian-neovim/issues)
  here. Debian and the authors of the programs do not make these packages.

## Uninstall

```bash
sudo apt remove neovim tree-sitter-cli lazygit btm git-delta neovide fonts-nerd-symbols
sudo rm /etc/apt/sources.list.d/debian-neovim.sources /etc/apt/keyrings/debian-neovim.gpg
sudo apt update
```

After that, `sudo apt install neovim` installs Debian's own version again.
