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

## Workflows

- `debian-12.yml` and `debian-13.yml` run daily and are independent: each checks
  for a new Neovim release, builds it, runs the smoke tests and Neovim's own test
  suite, and creates its own GitHub release (`deb13-0.13.0-1`). To rebuild the
  current version with a new package revision, run one by hand with `rebuild`
  enabled.
- `build.yml` holds the steps they share.
- `publish.yml` signs and deploys the site with the newest packages for every
  Debian release. Both workflows call it; run it by hand after changing
  `web/index.html`.

To replace a bad build, rebuild it instead of deleting its release. The tag of a
deleted release can never be used again. The next run skips past it only while
the site still serves that build, and the site drops it on the next deploy.

To drop a Debian release, delete its workflow and remove it from
`DEBIAN_RELEASES` in `publish.yml`. Debian 12 has LTS until 30 June 2028.

To add one, copy a workflow and add the release to `DEBIAN_RELEASES` and to
`codenames` in `scripts/build-repo.sh`.

In both cases update the texts in `README.md` and `web/index.html`. They name the
Debian releases, and the page also names the Neovim version each one ships.

## When neovim's tests stop a release

Nothing is published, and the site keeps the previous build. The failed tests are
listed at the end of the "Neovim tests" step.

- To rule out a random failure, use "Re-run failed jobs".
- If the package is at fault, fix it.
- If the test cannot pass in our container, add its full name and the reason to
  the list in `scripts/test-neovim.sh`.

## Local builds

The scripts run in a plain Debian container of the target release:

```bash
docker run --rm -e MAINTAINER="Me <me@example.com>" -v src:/src -v "$PWD:/w" -w /w debian:13 \
  scripts/build-deb.sh 0.13.0 16d7f0183c8213197910de9c444f7e918d30cf30 1 out /src
docker run --rm -v "$PWD:/w" -w /w debian:13 \
  sh -c 'scripts/smoke-test.sh clean 0.13.0 out/*.deb'
docker run --rm --init --network host -v src:/src -v "$PWD:/w" -w /w debian:13 \
  scripts/test-neovim.sh /src
docker volume rm src
```
