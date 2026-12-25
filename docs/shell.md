# Shell functions and aliases

[← README](../README.md)

## Functions and modules (`lib/`)

`env.sh` sources `lib/common.bash` first. Every `lib/init-*.bash` file then loads automatically.

While it loads, `env.sh` switches alias expansion off (`unsetopt aliases` in
zsh, `shopt -u expand_aliases` in bash) and restores it afterwards. Both shells
expand aliases at *parse* time, so an alias you already have whose name matches
one of the 64 functions this chain defines — `info`, `ok`, `step` and `backup`
among them — would otherwise turn that function's definition into a parse error
that silently discards the rest of the file. Your own aliases are left alone;
only expansion is paused, and only until the last line of `env.sh`.

| Function / variable | Module | Description |
|---|---|---|
| `bckup <label> <path>...` | `init-bckup` | Timestamped `tar.gz` of files in the current directory |
| `env-install` `pydev-install` | `init-install` | Front doors for `tools/install.sh` and `tools/install_pydev.sh` (see [Install helpers](#install-helpers-tools--lib)) |
| `gu-update-all [-n] [-y]` | `init-gu-update` | Fetch every repo under `$WORK`, then `gu update` the ones that only need a fast-forward, after asking. Lists the rest and leaves them alone |
| `go_project <name> [0\|1]` | `init-go-projects` | `cd` to `$WORK/<name>`, set `PROJECT_NAME`, update the prompt, open its workspace in your editor (`$EDITOR_APP`, default Cursor via `cursor-ide`; `0` = don't) |
| `go-<name>` | `init-project-aliases` | Generated alias per folder in `$WORK` for `go_project <name>` |
| `env-allow [dir]` `env-deny [dir]` | `init-local-env` | In an interactive shell, source typical home Unix env files (`.alias`, `.aliases`, `.alias.local`, `alias.user` in `~/.config/env/`, and the other `DOTFILE_*` families), then load the project's venv and `./.env` at start and after `cd` ([Project venv and .env](#project-venv-and-env)). These two commands change your answer for a directory |
| `change_prompt [prefix]` | `init-terminal` | Put a project prefix in front of the prompt, e.g. `(myproj) `. No argument uses `$PROJECT_NAME`, or `NONE`. Works in bash as well as zsh now, and honours its argument; it used to set zsh's `PROMPT` only, and ignore what you passed |
| `env_prompt_apply [prefix]` `env_prompt_render` `ENV_PROMPT_*` | `init-prompt` | The interactive prompt: the colour of the user, the host and the path, the separator between them, and whether the path is the last directory or all of it. `env-prompt` is the command for it; the settings live in `.env.host` ([Customize](customize.md#prompt), [Commands](commands.md)) |
| `info` `warn` `err` `debug` `success` `ok` `die` | `common` | Colored log helpers. `ok` is `success`. `die` prints with `err` and exits 1. `warn` shows at the default verbosity; `BU_VERBOSE_LEVEL` 2 adds `debug` |
| `show_help` `handle_help` `file_mode` `editor_open` | `common` | Help text for `bin/` and `tools/install.sh` (header comments), file modes, and opening a path in `$EDITOR_APP` |
| `path_prepend VAR DIR` | `env.sh` | Put `DIR` at the front of a colon list such as `PATH`, once |
| `EDITOR`, `LANG` | `init-editor` | Editor and locale defaults |
| — | `init-paths`, `init-pyenv`, `init-nvm`, `init-iterm2` | `PATH`/`MANPATH`, pyenv, nvm and iTerm2 integration if installed. The two that ship one file per shell are loaded per shell: iTerm2's `~/.iterm2_shell_integration.zsh` under zsh and `.bash` under bash, and nvm's `bash_completion` under bash only (`nvm.sh` itself loads in both). For nvm completion under zsh, run `autoload -U +X bashcompinit && bashcompinit` in `~/.zshrc.local` before `env.sh` and source the file yourself |

## Project venv and .env

At start and after `cd`, an interactive `zsh` or `bash` loads, in this order:

1. A virtualenv you activated yourself is left alone.
2. Otherwise the first of `.venv`, `venv` that holds both `pyvenv.cfg` and
   `bin/activate`, searched from the current directory up to the git root
   (current directory only outside a repo). It is deactivated when you leave.
   If you run `deactivate` yourself it stays off until you leave the project.
3. Without one, pyenv's `.python-version` applies.
4. `./.env`, current directory only, so its settings win. Its variables stay set
   after you leave; deactivating a venv restores the `PATH` from before it.

Folder names and order are in `config/autoload.yaml`. Conda, and Poetry or
Pipenv environments kept outside the project, are not activated.

**Approval.** A project's `.env` and `activate` run as you.

| `ENV_AUTOLOAD` | What happens |
|---|---|
| `1` | Loaded without asking, including in a fresh clone. Setup writes this into your rc file |
| `0`, or unset | `load <file>? [y/N]`. Yes and no are remembered with a checksum; a changed file is asked about again |

A "no" (from the prompt or `env-deny`) also holds under `1`, until
`env-allow`. With no terminal to ask on, the file is skipped with one line.

Answers are in `~/.config/env/autoload.tsv` (or `$ENV_AUTOLOAD_STATE`). Delete
the file to forget them all. An interrupted prompt records and loads nothing.

To be asked instead, set `ENV_AUTOLOAD=0` on the line setup wrote
above `source .../env.sh`; setup does not overwrite your value, and adds no line when
`~/.zshrc.local` or `~/.bashrc.local` already sets one.

A path with a control character in it is never loaded, and a store that cannot be
read loads nothing.

## Install helpers (`tools/` + `lib`)

Install entry points live in `tools/`, not `bin/`. Per-tool scripts are always
`install_<name>.sh`; the orchestrator is `install.sh` (see [Tools](setup.md#tools)).

After `env.sh` loads, these shell functions forward to the scripts:

| Function | Script | Description |
|---|---|---|
| `env-install` | `tools/install.sh` | Dev tools: the menu by default; or `--list`, `--all`, `--missing`, `--installed`, `--tool NAME`, `--mode MODE` (also the bare words `all`, `missing`, `installed`, `update`, `reinstall` and tool names) |
| `pydev-install` | `tools/install_pydev.sh` | pyenv (pyenv.run, with confirmation) plus default Python (`PYDEV_PYTHON`, default 3.11.8) |

`env-install` with no arguments shows the menu: `m` installs the missing tools,
`u` updates the installed ones, `a` reinstalls everything and `0` does nothing
(see [Tools](setup.md#the-menu)). With tool names it becomes `--tool` for each
name; `all`, `missing` and `installed` become the matching selector, and
`update` and `reinstall` add the mode. Pass through native flags when you use
them:

```bash
env-install --list
env-install --dry-run --all
env-install --tool gh
env-install update                      # --installed --mode update
env-install --all --mode reinstall --dry-run
```

In scripts, call `"$BU/tools/install.sh"` directly (functions are not available
in non-interactive shells). Use `-y` when the caller already confirmed.

## Aliases (`skel/dotfiles/alias`)

`setup-env.sh --only dotfiles` copies `skel/dotfiles/alias` to
`~/.config/env/aliases`, and `env.sh` loads that copy, so edits to it apply. After
a pull, run the same step to update it; a copy you have edited is replaced only
if you say so. Without a copy, `env.sh` loads the repo's file.

Several of these call tools that come with the gu package ([Commands](commands.md#from-good-utils)).

| Alias | Does |
|---|---|
| `up` | `cd ..` |
| `wrk` | `cd $WORK` |
| `dl` | `cd $DL` |
| `docs` | `cd $DOCS` |
| `so` | Reload your shell rc file |
| `c`, `cls` / `x` | Clear screen / exit |
| `ll` / `la` / `l1` | `ls -lart` / `ls -a` / `ls -1` |
| `h` / `t` / `m` | `head -20` / `tail -20` / `more` |
| `o` | `fu-open` |
| `lock` / `unlock` / `mkexe` | `chmod -R 700` / `755` / `755` |
| `bckup <name> <files>` | Timestamped `tar.gz` of files (`init-bckup`) |
| `chkpath` / `chkenv` | `env-check-path` / `env-check` |
| `check-path` / `check-env` | `env-check-path` / `env-check` |
| `env-check-ld-library-path` | `env-check-path --var LD_LIBRARY_PATH` |
| `fu-unix2dos` | `fu-dos2unix --to-dos` |
| `gu-<command>` | `gu <command>` for `ws`, `ctx`, `prs`, `pr`, `ci`, `threads`, `branches`, `br`, `lock`, `unlock`, `readme`, `release`, `auth`, `worktree` and `fork`; `gu-locks` is `gu lock --status` |
| `gu-status`, `gu-pr-status`, `gu-pr-review`, `gu-merge`, `gu-actions`, `gu-repo`, `gu-fork-sync` | What a skill looks at first; in the same order: `/gu-git-status`, `/gu-gh-pr-status`, `/gu-gh-pr-review`, `/gu-gh-merge`, `/gu-gh-actions`, `/gu-gh-repo`, `/gu-gh-fork-sync` |
| `gu-status-all`, `gu-lock-all`, `gu-unlock-all`, `gu-locks-all`, `gu-worktree-all`, `gu-pr-status-all` | The same kind of view or action over every repo under `$WORK` |
| `gu-update-all [-n] [-y]` | Fetch every repo under `$WORK`, then `gu update` the ones that only need a fast-forward, after asking. Lists the rest and leaves them alone (`init-gu-update`) |
| `wt` | `gu worktree` (any subcommand: `wt --list`, `wt add`, …). `wt --list` groups worktrees by repo with PR and status. See [Worktree flow](worktree-flow.md) |
| `wt-list` | `gu worktree --list --fetch --gh`: this repo's worktrees, with `merged` / `merged(#n)` notes (add `--all-repos`, or `/gu-git-worktree-all`, for every repo) |
| `wt-add` | `gu worktree --add`: `wt-add <repo> <branch> [--name <name>]`, or `wt-add <repo> --pr <n>` |
| `wt-mv` | `gu worktree --move`: `wt-mv <path> <new-name> [--branch]` |
| `wt-rm` | `gu worktree --remove --delete-branch`: removes a clean worktree, and its branch only if merged |
| `wt-cleanup` | `gu worktree --cleanup`: lists worktrees that are safe to delete (clean and merged, or folder already gone), then asks: remove all, select one by one, or none. `--apply` removes them all without asking; `-n` only lists |
| `wt-reset` | `gu worktree --reset`: plan moving stray worktrees into `<repo>/.claude/worktrees`; add `--apply` to move (`--all` includes Cursor's). See [Worktree flow](worktree-flow.md#gather-stray-worktrees) |
| `cleanup` | Delete `.DS_Store` files below `.` |
| `clean-temp-files` | Delete `*~` files, hidden ones too, and `*.swp *.swo *.bak *.tmp *.orig *.rej` files in `.` (not below it). Takes no arguments |
| `clean-bak-files` | Delete `*.bak` and `*.bak-*` files in `.`, hidden ones too (not below it). Directories are left alone. Takes no arguments |
| `brewup` | `brew update && brew upgrade` |
| `pyclean` / `pipclean` / `brewclean` | Clear `__pycache__` / pip cache / Homebrew cache |
| `showfiles` / `hidefiles` | Show / hide hidden files in Finder (macOS) |
| `code`, `vscode`, `gh-desktop` | Open the app (macOS) |
| `cursor` | `cursor-ide`: open Cursor in IDE mode (see [Cursor](cursor.md)) |
| `wsc` | `create-work-shortcuts`: a Desktop workspace file per directory in `$WORK` |
| `pbps` | `pbpaste` |
| `env-install` | `tools/install.sh` (function; see [Install helpers](#install-helpers-tools--lib)) |
| `pydev-install` | `tools/install_pydev.sh` (function) |
