# Commands (`bin/`)

[← README](../README.md)

Everything in `bin/` is on `PATH`. Run any command with `-h` for usage: it prints
the script's header comment.

| Command | Description |
|---|---|
| `default-browser` | Switch the default browser (macOS: Chrome / Choosy) |
| `cursor-ide [--check\|--restart\|--no-fix\|--agent] [args]` | Open Cursor in IDE mode, fixing the saved mode first when needed. `--agent` switches to Agents mode instead (alias `cursor`; see [Cursor](cursor.md)) |
| `cursor-sync [status\|apply\|export]` | Copy the repo's `cursor/` settings into Cursor's User folder and install its extensions (see [Cursor](cursor.md)) |
| `env-toolcheck.sh [--reset] [-q]` | Dev tools as recorded in `~/.setup-env.manifest` against the machine now; `DRIFT` lines where they differ (exit 1). `--reset` rebuilds the manifest from a fresh check. See [Setup](setup.md#re-running-the-change-log-and-the-tool-manifest) |
| `env-doctor [-q]` | Read-only health report: shell wiring, `PATH`, `.env.host`, prerequisites, Claude skills, [Code Mode](claude-code.md), SSH links, Cursor settings and IDE mode, Desktop shortcuts, tools. `warn`/`FAIL` lines say how to fix them; exit 1 only on `FAIL` (see [Setup](setup.md#checking-a-machine)) |
| `env-prompt [--show\|--preview [bash\|zsh]\|--list-colors\|--set KEY=VALUE ...]` | Colours and layout of the interactive prompt. `--show` (the default) prints the live settings and the prompt string for both shells, and exits 2 on a value the engine would ignore; `--preview` draws it without touching any shell; `--set` writes the block in the git-ignored `.env.host`, with a backup, after checking every value. `-y` lets it create `.env.host` (see [Customize](customize.md#prompt)) |
| `create-work-shortcuts [--list\|--dry-run\|--adopt\|--prune\|--exclude NAME]` | Write a `<name>.code-workspace` on the Desktop for each directory in `$WORK` (alias `wsc`; see [Desktop shortcuts](setup.md#desktop-shortcuts)) |
| `create-cursor-ide-shortcut [--dir PATH] [--name NAME] [-y]` | macOS: write `<Desktop>/<name>.app` that opens that workspace through `cursor-ide --yes`, so a double-click starts Cursor in IDE mode. No arguments: ask which directories under `$WORK`. An existing app is replaced (see [Cursor](cursor.md)) |
| `create-cursor-agent-shortcut [--dir PATH] [--name NAME] [-y]` | Same, for Agents mode: `<Desktop>/<name>-agent.app` runs `cursor-ide --agent --yes`. An existing app is replaced |
| `pin-env-repo.sh [status\|add\|list\|move\|verify]` | Run from inside **another** repo: pin this one as a git submodule at a release tag, show what is pinned against the releases that exist, move the pin, and `verify` that the committed gitlink really is that tag's annotated commit (exit 1 on `FAIL`, for a consumer's CI). Stages the pin and prints the commit; never pushes, and needs nothing but git (see [Releases](release.md)) |
| `gu-update [-a] [-n] [-y] [repo...]` | Fetch and fast-forward the current repo (or the named ones, or all with `-a`); list what it left alone. The non-interactive side of `/gu:update`; runs `gu update` from the gu package |
| `gu-update-all [-n] [-y]` | Alias for `gu-update --all`: every repo under `$WORK` |
| `gu-push [-m MSG]... [-b BRANCH] [--path P] [--to-default] [-n] [-y] [-f] [repo]` | Commit the working tree and push it to a safe branch: shows the plan, asks once, then commits and pushes. Refuses the default or a protected branch, a locked repo, an operation in progress, a secret in the diff, a README gap on the default branch, an unpushed submodule and a diverged branch. `-f` does the lot with no questions (the refusals still hold). The non-interactive side of `/gu:push`; runs `gu push`, one repo at a time, `/gu:push-all` loops it |

## Commands from the gu package

These were in `bin/` and are now published in [good-utils](https://github.com/amit-varde/good-utils). env installs them
(`./setup-env.sh --only gu`, see [gu](gu.md)), so they are still on `PATH`.

| Command | Description |
|---|---|
| `gu` | git utils: the command-line half of the `/gu:<name>` skills (`gu help`). env adds `gu-<command>`, `gu-<skill>` and `wt` aliases ([gu](gu.md)) |
| `env-scan [--repo DIR] [--staged] [--only\|--skip CATEGORY]` | Scan what git would commit for secrets, key/token assignments, absolute home paths, email addresses and your own `.blocklist.local` terms. Prints file and line, never the matching text; exit 1 on findings |
| `env-scan-commits [--repo DIR] [--range A..B]` | Check the author and committer identities of new commits against `identities.yaml` |
| `env-check` | Check that environment variables are set (alias `check-env`). Secret-looking values show as `(hidden)` |
| `env-check-path [--var NAME] [term]` | Show `PATH` (or any path variable) entries and flag duplicates (alias `check-path`) |
| `fu-open` | Open a file with the right app for its extension (alias `o`) |
| `fu-split-file` | Split a text file into chunks at line boundaries |
| `fu-dos2unix [--to-dos]` | Convert line endings, in place (alias `fu-unix2dos` = `--to-dos`) |
| `fname [file\|dir]` | Full path with symlinks resolved. No argument = current dir |
| `run-cmd` / `run-make` / `run-py` | Run a command, `make` or a Python script, logging the output to `$RUN_OUT` |
| `pydev` | Show Python environment info (pyenv, pip, venv) |
| `pypi-setup-project` / `pypi-validate-project` | Create PyPI packaging files, and check a project for PyPI compliance |

## Installers

Dev-tool installers are **not** in `bin/`. They live under `tools/` (`install.sh`
and `install_<name>.sh`). After you source `env.sh`, use the shell functions
`env-install` and `pydev-install` (see [Shell](shell.md#install-helpers-tools--alias)
and [Tools](setup.md#tools)).

Names marked *alias* are defined in `alias`, so they work in your interactive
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
