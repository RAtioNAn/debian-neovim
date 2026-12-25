# Maintenance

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
