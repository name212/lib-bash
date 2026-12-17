# lib-bash

Modular Bash (`>= 4.2`) framework and CLI engine for building standalone, idempotent server/system initialization scripts with ordered phases, subcommands, unified CLI/ENV configuration, GNU `screen` wrapping, and interactive rollback support.

## Dependencies

Should be installed on the build/development machine:
- `bash` >= 4.2
- `make`
- GNU `sort` (with `-V` version sort support), GNU `find`, GNU `sed`, `grep` (with `-P` PCRE support)
- `ssh`, `scp`, `stty` (for remote deploy targets)
- Uses [makefile-inc/agents-dev](https://github.com/makefile-inc/agents-dev) (included via `makefile-agents`)

## Install

### As submodule

1. Add `lib-bash` as a Git submodule:

```bash
git submodule add git@github.com:name212/lib-bash.git lib-bash
```

2. Checkout to the target version:

```bash
pushd .
cd lib-bash
git fetch -a && git checkout v0.14.0
popd
```

3. Include in your root `Makefile`:

- If you already include `makefile-common`:

```Makefile
include $(CURDIR)/makefile-common/include.mk.inc
include $(CURDIR)/lib-bash/include.mk.inc
```

- Or include `include.mk.full.inc` (also pulls `makefile-common` from `makefile-agents`):

```Makefile
include $(CURDIR)/lib-bash/include.mk.full.inc
```

**WARNING!** If you use submodules in GitHub Actions, configure `actions/checkout` with `submodules: "recursive"`:

```yaml
    steps:
      - name: Checkout
        uses: actions/checkout@v6.0.2
        with:
          fetch-depth: 0
          submodules: "recursive"
          ref: ${{ github.event.pull_request.head.sha }}
```

### Update as submodule

```bash
make lib-bash/upgrade/module CHECKOUT_TO="v0.14.0"
```

or to the latest tag:

```bash
make lib-bash/upgrade/module
```

## Usage in Consumer Repositories

### 1. Create `src/main.sh`

`lib-bash` provides the `main` entrypoint function in `src/include/99_base_main.sh`, leaving execution invocation to your repository's `src/main.sh` wrapped in an idempotent `{ ... }` block:

```bash
#!/usr/bin/env bash

# start idempotent run
{

set -Eeuo pipefail

# Optional: override default help header message
# export INIT_MSG_HELP="Init target host."

main_exit_code="0"

if main "$@"; then
    true
else
    main_exit_code="$?"
    screen_print_exit_code_for_extract "$main_exit_code"
fi

exit "$main_exit_code"

# end idempotent run
}
```

### 2. Add Phases and Commands

- **Phases (`src/include/phase_XX_<name>.sh`)**: Register `PHASES_WITH_INDEX["<name>"]="<XX>"` and define `phase_<name>_run`, `phase_<name>_help`, and `phase_<name>_disable_env`. Phases run in `sort -V` order of their index.
- **Commands (`src/include/cmd_XX_<name>.sh`)**: Append `COMMANDS_LIST+=("<name>")` and define `cmd_<name>_run` and `cmd_<name>_help`. Invoked via `./main.sh cmd <name> [args...]`.

### 3. Build Target Script

Build the standalone executable (`$(CURDIR)/main.sh` by default, customizable via `SET_LIB_BASH_MAIN_FILE`):

```bash
make lib-bash/build/main
```

#### Build Customization Options

- **Multi-layer repository inheritance (`PARENT_BUILD_ROOT_DIR`)**: When building a repository that extends an intermediate `lib-bash`-based repository (e.g. `lib-bash` -> `vps-init` -> your repository), pass a comma-separated list of parent directories ordered from base to most specific. Modules are merged layer by layer in `sort -V` order, and file overrides resolve from most specific to base:

```Makefile
VPS_INIT_DIR = $(CURDIR)/vps-init
LIB_BASH_DIR = $(VPS_INIT_DIR)/lib-bash

SET_LIB_BASH_MAIN_FILE = $(CURDIR)/sync.sh
include $(LIB_BASH_DIR)/include.mk.full.inc

lib-bash/build/main: export PARENT_BUILD_ROOT_DIR = $(LIB_BASH_ROOT_DIR),$(VPS_INIT_DIR)
build: lib-bash/build/main
```

- **Skip specific `lib-bash` modules (`SKIP_BASH_LIB_FILES`)**: Pass a comma-separated list of file basenames from `lib-bash/src/include/` to exclude them from the compiled bundle:

```bash
SKIP_BASH_LIB_FILES="20_base_users_01_fn.sh,20_base_users_02_extract_config.sh" make lib-bash/build/main
```

- **Running on systems with pure POSIX `/bin/sh` (`WRITE_SHEBANG_LIB_BEFORE_MAIN=true`)**: If the target script may be executed under `/bin/sh` instead of `bash`, build with `WRITE_SHEBANG_LIB_BEFORE_MAIN=true`. This prepends `lib-shebang.sh` (`rerun_script_with_new_shebang`) before `main_header.sh` so you can re-execute the script under `bash`:

```bash
WRITE_SHEBANG_LIB_BEFORE_MAIN=true make lib-bash/build/main
```

Inside your entrypoint (before `set -Eeuo pipefail` or Bash-specific syntax), call `rerun_script_with_new_shebang "$0" "$@"` when `BASH_VERSION` is empty:

```sh
if [ -z "${BASH_VERSION:-}" ]; then
    rerun_script_with_new_shebang "0" "@"
fi
```

### 4. Makefile Targets

#### Build
- `lib-bash/build/main` - compile consumer entrypoint (`SET_LIB_BASH_MAIN_FILE`, default `$(CURDIR)/main.sh`).
- `lib-bash/build/lib` - compile standalone libraries (`lib.sh`, `lib-bash.sh`, `lib-shebang.sh`).
- `lib-bash/build/all` - run both `lib-bash/build/main` and `lib-bash/build/lib`.

#### Testing
- `lib-bash/tests/run` - discover and run `*.test.sh` files in `INCLUDE_DIR` prepended with `LIB_FILE` (`RUN_ONLY=<file>.test.sh` to run a single suite).
- `lib-bash/tests/keep-files/run` - same as `lib-bash/tests/run`, keeping generated temporary test scripts for debugging.

#### Remote Deploy & Cleanup
- `lib-bash/deploy/no-sudo-password` - copy built script (and optional `CONF=path.env`) to `/root/sync/` on `HOST=user@ip` (optional `PORT=22`) using passwordless `sudo`.
- `lib-bash/deploy/with-sudo-password` - same as above, prompting for `sudo` password via `stty -echo`.
- `lib-bash/deploy/debug/no-sudo-password` / `lib-bash/deploy/debug/with-sudo-password` - build `main.sh` and deploy in one step.
- `lib-bash/deploy/cleanup/no-sudo-password` / `lib-bash/deploy/cleanup/with-sudo-password` - remove deployed script and config from `/root/sync/` and `/tmp/`.

## Global CLI Arguments & Environment Variables

All consumer scripts built with `lib-bash` inherit the following global options (when running a single `phase` or `cmd`, pass global flags **before** the `phase`/`cmd` keyword or provide them via environment variables):

### Help
- `-h` | `--help` - show global help message, or help for a specific phase/command when combined with `phase <name>` or `cmd <name>`.

### Configuration File
- `--config PATH` (env `CONFIG_PATH`) - path to a `.env` configuration file to source before running. Pre-existing process environment variables take precedence and are preserved if modified by the config file.
- `--skip-remove-config-on-phase` (env `SKIP_REMOVE_CONFIG_ON_PHASE=true`) - skip appending the `remove_passed_config` cleanup phase when running a single phase.

### Interactive Prompts
- `--not-ask` (env `NOT_ASK=true`) - automatically confirm standard `ask_user` prompts without interactive input. (Critical connection-risking confirmation prompts still require explicit confirmation.)

### Logging
- `--log-enable-debug` (env `LOG_ENABLE_DEBUG=true`) - enable debug log output to `stderr`.
- `--log-file PATH` (env `LOG_SCRIPT_FILE`) - write structured logs (`[$date] || [$level]: $msg`, including debug messages) to the specified file.
- `--log-add-unix-seconds-to-file-path` (env `LOG_UNIX_SECONDS_TO_PATH=true`) - append current Unix timestamp suffix (`.<unix_seconds>`) to `--log-file`.

### GNU `screen` Execution
- `--screen-enable-run-via-screen` (env `SCREEN_ENABLE_RUN_VIA_SCREEN=true`) - install `screen` if missing and re-execute the script inside a detached/logged `GNU screen` session, forwarding the inner `main` exit code upon completion.
- `--screen-records-dir DIR_PATH` (env `SCREEN_RECORDS_DIR`) - directory to store `screen` session log recordings (default `${HOME}/${session_name_prefix}` if `HOME` is set, otherwise `/root`).
- `--screen-session-name-prefix NAME` (env `SCREEN_SESSION_NAME_PREFIX`) - prefix for generated `screen` session names (default `server-init`).

### Temporary Files
- `--tmp-dir PATH` (env `SYNC_FS_TMP_DIR`) - base directory for temporary files and config backups created during execution (default `/root/tmp-sync`).

## Development

### Repository Structure

```text
lib-bash/
├── .github/workflows/
│   └── check_pull_request.yml          # CI checks: .gitignore sync, rebuilt lib*.sh diff, and unit tests
├── hack/
│   └── build.sh                        # Module compiler (merges parent/child src/include/*.sh in sort -V order)
├── makefile-agents/                    # Git submodule (makefile-inc/agents-dev + makefile-common)
├── src/
│   ├── main_header.sh                  # Default shebang and set -Eeuo pipefail header
│   └── include/
│       ├── 00_base_const_fn.sh         # Base constants and low-level helpers
│       ├── 01_base_echo.sh             # Colored stderr loggers and file logging
│       ├── 02_base_type_*.sh           # Type checks, strings, trim, split, join, diff, password, arrays, dicts, timestamps
│       ├── 03_base_system_*.sh         # Traps, .env loader, retries, user input, FS/permissions/sync, pkg (apt/apk), service (systemd/init.d), network
│       ├── 04_base_phases.sh           # Phase and command registry/runner
│       ├── 05_base_args.sh             # CLI/ENV argument extraction and filtering
│       ├── 06_base_validate_*.sh       # Argument validators
│       ├── 07_base_global_args_*.sh    # Global CLI/ENV flags (--help, --config, --not-ask, --log-*, --screen-*, --tmp-dir)
│       ├── 08_base_expect.sh           # coproc-based interactive expect runner
│       ├── 08_base_screen.sh           # GNU screen self-wrapping and exit code extraction
│       ├── 09_base_run_ask_or_revert.sh # Timeout-based confirmation with automatic revert callback
│       ├── 11_base_*.sh                # Download helpers and jq wrappers
│       ├── 20_base_users_*.sh          # User, group, sudoers, and SSH authorized_keys helpers
│       ├── 99_base_main.sh             # Main CLI orchestrator functions
│       └── *.test.sh                   # Colocated unit tests (excluded from compiled bundles)
├── include.mk.inc                      # Entrypoint for consumer Makefiles (includes run-tests.mk and lib-bash.mk)
├── include.mk.full.inc                 # Full entrypoint including makefile-common
├── lib-bash.mk                         # Build, submodule upgrade, and remote deploy Makefile targets
├── run-tests.mk                        # Test runner target (lib-bash/tests/run)
├── Makefile                            # Self-build and unit test targets
├── lib.sh                              # Compiled full library (all src/include/*.sh)
├── lib-bash.sh                         # Compiled core library ([0-9]+_base_*.sh)
└── lib-shebang.sh                      # Standalone POSIX sh shebang re-exec helper
```

### Build & Run Self-Tests

- Rebuild `lib.sh`, `lib-bash.sh`, and `lib-shebang.sh` (must be committed whenever `src/` changes):

```bash
make build
```

- Run all unit tests:

```bash
make tests/run
```

- Run a single test suite:

```bash
make tests/run RUN_ONLY=02_base_type_05_dict.test.sh
```
