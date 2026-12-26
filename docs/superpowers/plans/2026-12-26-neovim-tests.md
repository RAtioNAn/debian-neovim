# Plan: run neovim's own tests before a release

**Goal:** a package is released only if neovim's own test suites pass on the build
it was made from.

**Design:** `docs/superpowers/specs/2026-12-25-apt-repo-design.md`.

**Status:** done.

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
- `vim.system SystemObj:close() stops the process (SIGTERM, SIGKILL), also via
  Task:close()`. Found later, in 3 of 11 local runs. It expects SIGTERM to
  kill `nvim` before it installs its own handler, about 2 ms after the start.
  Skipped.
- Seven `vim.pack` tests on Debian 12. Its git 2.39 lists `HEAD` as one more
  branch. This only changes a list on the screen. Skipped on Debian 12.

On GitHub's runners the new step takes about 4 minutes. It passes on both Debian
releases, on amd64 and arm64.

## Constraints

- All three suites are required, on both Debian releases and both architectures.
- Skipped tests are listed by full name, each with a reason. No wildcards.
- The tests do not run as root.
- The package itself does not change, so nothing has to be rebuilt or published.

## Tasks

### 1. Rename the current tests to smoke tests

- [x] `git mv scripts/test-deb.sh scripts/smoke-test.sh` and fix the usage line in
      it. Arguments stay: `smoke-test.sh clean|upgrade VERSION DEB`.
- [x] `build.yml`: rename the step `Test` to `Smoke tests` and call the new name.
- [x] Check: `git grep test-deb` finds nothing after task 4.

### 2. Keep the source tree after the build

- [x] `scripts/build-deb.sh VERSION COMMIT REVISION OUT_DIR [SRC_DIR]`. Builds in
      `SRC_DIR` if it is given, otherwise in a temporary directory as now.
- [x] Check: a build with `SRC_DIR` leaves `build/bin/nvim` there, and a build
      without it still works.

### 3. `scripts/test-neovim.sh SRC_DIR`

Runs as root in a container of the same Debian release, with `SRC_DIR` at the path
it was built in.

- [x] Installs what the tests need, creates the `en_US.UTF-8` locale and an
      ordinary user, and gives that user the tree.
- [x] Runs `unittest`, `oldtest` and `functionaltest-parallel`. The last one runs
      to the end even if a test fails, then `functionaltest-summary` prints the
      failed tests at the bottom of the log.
- [x] Keeps the skipped tests as plain names and turns them into Lua patterns for
      `--filter-out`.
- [x] `build.yml`: the build step gets the volume, and a new step `Neovim tests`
      runs after `Smoke tests` with `--init --network host` and
      `timeout-minutes: 20`.
- [x] Check on Debian 12 and 13: exit code 0 with the skip list. With an empty
      list: exit code 1, and the summary names the failed tests.

### 4. Documentation

- [x] Design: the new step, the new names and the reason the suites are required.
- [x] `docs/maintenance.md`: the local commands, and what to do when a neovim test
      stops a release. Read the summary; if the package is at fault, fix it; if
      the test does not fit our container, add its name and the reason to the list.
- [x] The plan of 2026-12-25: the new script names.

### 5. Try it on GitHub without a release

- [x] Push a temporary branch with a workflow that runs only the build, the smoke
      tests and the neovim tests, for both releases and both architectures.
- [x] Check: four green jobs. Note the time and any test that fails only there.
- [x] Delete the temporary branch and open the pull request.

## Review focus

- A test hangs: the step ends after 20 minutes and nothing is released.
- A test fails once by chance: "Re-run failed jobs" on GitHub is enough. Known
  case: `autocmd TermClose reports the correct <abuf>`, 3 failures in 1200
  repeats: `nvim` itself gets the SIGHUP meant for the terminal job. neovim closed
  its issue 15349 about this test as fixed. Not skipped, because it is this rare.
- A new neovim version brings a test that does not fit the container: the release
  waits, users keep the previous build.
- A skipped test is renamed upstream: it runs again and shows up as a failure.
