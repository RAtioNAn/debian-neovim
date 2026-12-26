# Plan: run neovim's own tests before a release

**Goal:** a package is released only if neovim's own test suites pass on the build
it was made from.

**Design:** `docs/superpowers/specs/2026-12-25-apt-repo-design.md`. Task 4 updates
it.

**Approach:** a separate step in the `package` job, after the smoke tests. The
build step leaves its source tree in a Docker volume, and the new step runs the
tests on that tree, so nothing is compiled twice. A failure stops the release, and
the site keeps serving the previous build.

A separate job was rejected: it would have to compile neovim again or pass the
whole tree between runners.

## Measured on 0.13.0 (arm64, 3 cores)

| Suite | Tests | Time | Debian 13 | Debian 12 |
| --- | --- | --- | --- | --- |
| `unittest` | 829 | 25 s | pass | pass |
| `oldtest` | 4994 | 63 s | pass | pass |
| `functionaltest` | 10560 | 2 min | 2 fail | 9 fail |

Four functional runs on Debian 13 failed in the same two tests, with and without
our hardening flags. The failures:

- `LSP cmd connects to lsp server via rpc.connect using hostname`. In Docker's
  default network `localhost` is only `127.0.0.1`, and the test listens on `::1`.
  It passes with `--network host`.
- `remote-ssh connect() returns the local socket of the tunnel`. Expects a
  prerelease version of neovim. Skipped.
- Seven `vim.pack` tests on Debian 12. Its git 2.39 lists `HEAD` as one more
  branch. This only changes a list on the screen. Skipped on Debian 12.

Not measured yet: amd64 and GitHub's runners.

## Constraints

- All three suites are required, on both Debian releases and both architectures.
- Skipped tests are listed by full name, each with a reason. No wildcards.
- The tests do not run as root.
- The package itself does not change, so nothing has to be rebuilt or published.

## Tasks

### 1. Rename the current tests to smoke tests

- [ ] `git mv scripts/test-deb.sh scripts/smoke-test.sh` and fix the usage line in
      it. Arguments stay: `smoke-test.sh clean|upgrade VERSION DEB`.
- [ ] `build.yml`: rename the step `Test` to `Smoke tests` and call the new name.
- [ ] Check: `git grep test-deb` finds nothing after task 4.

### 2. Keep the source tree after the build

- [ ] `scripts/build-deb.sh VERSION COMMIT REVISION OUT_DIR [SRC_DIR]`. Builds in
      `SRC_DIR` if it is given, otherwise in a temporary directory as now.
- [ ] Check: a build with `SRC_DIR` leaves `build/bin/nvim` there, and a build
      without it still works.

### 3. `scripts/test-neovim.sh SRC_DIR`

Runs as root in a container of the same Debian release, with `SRC_DIR` at the path
it was built in.

- [ ] Installs what the tests need, creates the `en_US.UTF-8` locale and an
      ordinary user, and gives that user the tree.
- [ ] Runs `unittest`, `oldtest` and `functionaltest-parallel`. The last one runs
      to the end even if a test fails, then `functionaltest-summary` prints the
      failed tests at the bottom of the log.
- [ ] Keeps the skipped tests as plain names and turns them into Lua patterns for
      `--filter-out`.
- [ ] `build.yml`: the build step gets the volume, and a new step `Neovim tests`
      runs after `Smoke tests` with `--init --network host` and
      `timeout-minutes: 20`.
- [ ] Check on Debian 12 and 13: exit code 0 with the skip list. With an empty
      list: exit code 1, and the summary names the failed tests.

### 4. Documentation

- [ ] Design: the new step, the new names and the reason the suites are required.
- [ ] `docs/maintenance.md`: the local commands, and what to do when a neovim test
      stops a release. Read the summary; if the package is at fault, fix it; if
      the test does not fit our container, add its name and the reason to the list.
- [ ] The plan of 2026-12-25: the new script names.

### 5. Try it on GitHub without a release

- [ ] Push a temporary branch with a workflow that runs only the build, the smoke
      tests and the neovim tests, for both releases and both architectures.
- [ ] Check: four green jobs. Note the time and any test that fails only there.
- [ ] Delete the temporary branch and open the pull request.

## Review focus

- A test hangs: the step ends after 20 minutes and nothing is released.
- A test fails once by chance: "Re-run failed jobs" on GitHub is enough. No
  automatic retries until this really happens.
- A new neovim version brings a test that does not fit the container: the release
  waits, users keep the previous build.
- A skipped test is renamed upstream: it runs again and shows up as a failure.
