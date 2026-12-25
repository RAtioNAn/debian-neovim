# debian-neovim

New NeoVim releases for Debian Stable.

An unofficial apt repository with the latest stable [Neovim](https://neovim.io)
for Debian 13 (trixie), amd64 and arm64. Packages are built from source by
[GitHub Actions](.github/workflows/release.yml), usually within a day of the
upstream release. This project is not affiliated with Neovim or Debian.

## Install

```bash
sudo apt install ca-certificates curl
sudo curl -fsSLo /etc/apt/keyrings/debian-neovim.gpg https://rationan.github.io/debian-neovim/debian-neovim.gpg
sudo curl -fsSLo /etc/apt/sources.list.d/debian-neovim.sources https://rationan.github.io/debian-neovim/debian-neovim.sources
sudo apt update
sudo apt install neovim
```

If Neovim from Debian is already installed, the last command replaces it and
removes `neovim-runtime`, whose files are part of this package. Later updates
arrive with a regular `apt upgrade`.

Signing key fingerprint:
`57F5 A8DB 4FE1 955F 6244 A47C 3F4C 8658 AA36 FA70`

## Older versions

The repository keeps the last three builds:

```bash
apt list -a neovim
sudo apt install neovim=<version>
```

## Uninstall

```bash
sudo apt remove neovim
sudo rm /etc/apt/sources.list.d/debian-neovim.sources /etc/apt/keyrings/debian-neovim.gpg
sudo apt update
```

After that, `sudo apt install neovim` installs Debian's own version again.

## Maintenance

One-time setup:

1. In Settings → Pages, set the source to "GitHub Actions".
2. Create a signing key used only for this repository:

   ```bash
   gpg --batch --passphrase '' --quick-generate-key debian-neovim ed25519 sign never
   ```

3. Store it as a secret of the `github-pages` environment:

   ```bash
   gpg --armor --export-secret-keys debian-neovim | gh secret set SIGNING_KEY --env github-pages
   ```

4. Keep a backup of the key and its revocation certificate (in
   `~/.gnupg/openpgp-revocs.d/`) offline.

The workflow runs daily. To rebuild the current version with a new package
revision, run it by hand with `rebuild` enabled.

The scripts run in a plain `debian:13` container, so a build can be tried
locally:

```bash
docker run --rm -e MAINTAINER="Me <me@example.com>" -v "$PWD:/w" -w /w debian:13 \
  scripts/build-deb.sh 0.13.0 16d7f0183c8213197910de9c444f7e918d30cf30 1 out
docker run --rm -v "$PWD:/w" -w /w debian:13 \
  sh -c 'scripts/test-deb.sh clean 0.13.0 out/*.deb'
```
