# Commands (`bin/`)

[← README](../README.md)

Everything in `bin/` is on `PATH`. Run any command with `-h` for usage: it prints
the script's header comment.

| Command | Description |
|---|---|
| `default-browser` | Switch the default browser (macOS: Chrome / Choosy) |
| `cursor-ide [--check\|--restart\|--no-fix\|--agent] [args]` | Open Cursor in IDE mode, fixing the saved mode first when needed. `--agent` switches to Agents mode instead (alias `cursor`; see [Cursor](cursor.md)) |
| `cursor-sync [status\|apply\|export\|rules]` | Copy the repo's `cursor/` settings into Cursor's User folder and install its extensions; `rules` copies `skel/cursor/rules/` into projects (see [Cursor](cursor.md)) |
| `env-toolcheck.sh [--reset] [-q]` | Dev tools as recorded in `~/.config/env/setup-env.manifest` against the machine now; `DRIFT` lines where they differ (exit 1). `--reset` rebuilds the manifest from a fresh check. See [Setup](setup.md#re-running-the-change-log-and-the-tool-manifest) |
| `env-reconcile [--all] [--import [--dry-run]] [path ...]` | Which copies setup made from `skel/` should come back into this checkout. Reads `~/.config/env/installed.tsv`. `--import` copies only a copy you changed while the repo file is still what was installed; it skips SSH host files, the generated dotfile block, and anything the secret scan flags. Exit 1 when an import, a review or a conflict remains (see [Setup](setup.md)) |
| `env-doctor [-q]` | Read-only health report: shell wiring, `PATH`, `.env.host`, prerequisites, Claude skills, [Code Mode](claude-code.md), SSH links, Cursor settings and IDE mode, Desktop shortcuts, tools. `warn`/`FAIL` lines say how to fix them; exit 1 only on `FAIL` (see [Setup](setup.md#checking-a-machine)) |
| `env-prompt [--show\|--preview [bash\|zsh]\|--list-colors\|--set KEY=VALUE ...]` | Colours and layout of the interactive prompt. `--show` (the default) prints the live settings and the prompt string for both shells, and exits 2 on a value the engine would ignore; `--preview` draws it without touching any shell; `--set` writes the block in the git-ignored `.env.host`, with a backup, after checking every value. `-y` lets it create `.env.host` (see [Customize](customize.md#prompt)) |
| `create-work-shortcuts [--list\|--dry-run\|--adopt\|--prune\|--exclude NAME]` | Write a `<name>.code-workspace` on the Desktop for each directory in `$WORK` (alias `wsc`; see [Desktop shortcuts](setup.md#desktop-shortcuts)) |
| `create-cursor-ide-shortcut [--dir PATH] [--name NAME] [-y]` | macOS: write `<Desktop>/<name>.app` that opens that workspace through `cursor-ide --yes`, so a double-click starts Cursor in IDE mode. No arguments: ask which directories under `$WORK`. An existing app is replaced (see [Cursor](cursor.md)) |
| `create-cursor-agent-shortcut [--dir PATH] [--name NAME] [-y]` | Same, for Agents mode: `<Desktop>/<name>-agent.app` runs `cursor-ide --agent --yes`. An existing app is replaced |

## From good-utils

`gu` and the general shell tools are not in env's `bin/`. They come with the gu
package (`env-install gu`), which puts them on `PATH`:

| Command | Description |
|---|---|
| `gu` | git and GitHub utilities (`gu help`): the command behind the `/gu-*` skills. `wt` and `wt-*` are env's short spellings of `gu worktree` (see [Worktree flow](worktree-flow.md)) |
| `env-scan`, `env-scan-commits` | The secret, PII and commit-identity scans ([Privacy](privacy.md#the-scan)) |
| `env-check`, `env-check-path` | Check environment variables and `PATH` entries (aliases `check-env`, `check-path`) |
| `fname`, `fu-open`, `fu-split-file`, `fu-dos2unix` | Resolve a path, open a file, split a file, convert line endings |
| `run-cmd`, `run-make`, `run-py` | Run a command and log its output to `$RUN_OUT` |
| `pydev`, `pypi-setup-project`, `pypi-validate-project` | Python environment info and PyPI packaging |

Each one prints its own usage with `-h`.

Dev-tool installers are **not** in `bin/`. They live under `tools/` (`install.sh`
and `install_<name>.sh`). After you source `env.sh`, use the shell functions
`env-install` and `pydev-install` (see [Shell](shell.md#install-helpers-tools--lib)
and [Tools](setup.md#tools)).

Names marked *alias* are defined in `skel/dotfiles/alias`, so they work in your interactive
shell but not inside scripts; call the real command there. `bin/` holds no
symlinks.

To add one: put an executable script in `bin/` (`chmod +x`). It is on `PATH`
in every new shell. Start it like the others, so it gets the log helpers and
`-h` for free:

```bash
: "${BU:=$(cd "$(dirname "$(realpath "${BASH_SOURCE[0]}")")/.." && pwd)}"
source "$BU/lib/common.bash"   # log helpers, show_help, handle_help, file_mode
handle_help "$@"                   # -h/--help prints the header comment
```
