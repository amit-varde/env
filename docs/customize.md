# Customize

[← README](../README.md)

## Change these first

| What | Where | Why |
|---|---|---|
| Clone source | `ENV_REPO` in `config/env.conf` **and** in `bootstrap.sh` | Repo `setup-env.sh` clones and updates from. Two places because `bootstrap.sh` runs before any clone exists and so cannot read `config/env.conf`; `tests/check-helper-drift.sh` fails the build if they disagree. To make the whole repo yours, fork it ([Forks](fork.md)) |
| Claude settings | `skel/claude/settings.json` | User settings copied to `~/.claude` by `setup-env.sh`. Code Mode is **on** by default (`env.CLAUDE_CODE_EXPERIMENTAL_CODE_MODE: "1"`). Full detail: [Claude Code](claude-code.md). |

## Where to change what

| To change | Edit | Notes |
|---|---|---|
| Machine paths | `.env.host` | Not in git; or export `WORK`/`DL`/`DOCS` before sourcing |
| Editor for workspaces (macOS) | `EDITOR_APP` in `.env.host` | Default `Cursor.app` (opened via `cursor-ide`); e.g. `export EDITOR_APP="Visual Studio Code.app"`. Used by `fu-open` and `go-<project>` |
| Cursor settings | `skel/cursor/settings.json`, `skel/cursor/extensions.txt` | Applied by `cursor-sync apply`; see [Cursor](cursor.md) |
| Claude working preferences | `skel/claude/CLAUDE.md.example` | `setup-env.sh` offers to copy it to `~/.claude/CLAUDE.md` only when you have none (default no). Edit your copy; keep company names and credentials out of it |
| Code Mode opt-out (one machine) | `skel/claude/settings.local.json` | Copy from `skel/claude/settings.local.json.example`; git-ignored. See [Claude Code](claude-code.md#turn-code-mode-off) |
| Model routing rule (optional, off) | `skel/claude/rules-available/model-routing.md` | `setup-env.sh --only claude` offers to copy it into `~/.claude/rules/` (default no); `rm` the copy to turn it off. See [Model routing](claude-model-routing.md) |
| Subagent default model (optional, off) | `env.CLAUDE_CODE_SUBAGENT_MODEL` in `skel/claude/settings.local.json` | What a subagent costs when nothing names a model. See [Model routing](claude-model-routing.md#subagent-default-model) |
| Your own `~/.alias`, `~/.aliases`, `~/.exports`, `~/.functions` ... | `config/env.conf` (`DOTFILE_*`) | The installed rc files source every dotfile variant you have. Edit the globs, then `setup-env.sh --only dotfiles` to rewrite the block in each rc file. `env-doctor` shows what matched; `ENV_DOTFILES_OFF=1` turns it off for one shell ([details](setup.md#your-own-dotfile-variants)) |
| vim, git identity | `skel/dotfiles/vimrc`, `skel/dotfiles/gitconfig.template` | `setup-env.sh --only dotfiles` copies `~/.vimrc` and creates `~/.gitconfig` from the template, each only when you have none. The template shows per-employer `includeIf` identities |
| Secret-scan terms | `.blocklist.local` (git-ignored; [format](privacy.md#your-own-terms)) | One regex per line (employer, project or personal terms); `env-scan` flags any file that matches |
| Aliases | `skel/dotfiles/alias` | Loaded last, can use everything else |
| Shell setup | add `lib/init-<name>.bash` | Picked up automatically |
| Commands | add a script to `bin/` | `chmod +x`; on `PATH` in new shells |
| SSH hosts | `skel/ssh/config.d/<host>.conf` + an `Include` line in `skel/ssh/config` | Personal user/key go in `skel/ssh/config.d/local.conf` (git-ignored) |
| Claude skills | `skel/claude/skills/<name>/SKILL.md` | Appears as `/<name>` |
| Prompt colours | `env-prompt --set user=red host=bgreen path=cyan`, or `ENV_PROMPT_COLOR_USER` / `_HOST` / `_PATH` in `.env.host` | `env-prompt --list-colors` shows the tokens, `--preview` draws the result. See [Prompt](#prompt) |
| Prompt layout | `env-prompt --set separator=' \| ' style=full suffix='$ '`, or `ENV_PROMPT_SEPARATOR` / `_PATH_STYLE` / `_SUFFIX` | `style` is `short` (last directory) or `full` (whole path) |
| Turn the prompt off | `env-prompt --set off`, or `ENV_PROMPT=off` | Leaves `PS1` exactly as your rc file set it |

## Prompt

`lib/init-prompt.bash` builds the prompt for every interactive bash and zsh, out
of shell builtins only: there is no cache file and no subprocess, so a prompt
costs nothing to draw. The default is the user in yellow, `@host` in green and
the last directory in white, with `" : "` between them:

```bash
env-prompt                           # what it is set to now, in both dialects
env-prompt --list-colors             # the colour tokens to choose from
env-prompt --preview zsh             # draw it, without changing any shell
env-prompt --set user=red path=208   # change it
```

`env-prompt --set` writes `ENV_PROMPT_*` exports into a marked block in
`.env.host`, which is git-ignored — so the prompt is per-machine and never
published. It checks every value before it writes anything, so a typo changes
nothing, and re-running the same `--set` reports `unchanged`. Nothing can change
the prompt of the shell you run it from: open a new one, or `so`.

Settings are `ENV_PROMPT`, `ENV_PROMPT_COLOR_USER`, `_HOST`, `_PATH`, `_SEP`,
`_PREFIX`, `ENV_PROMPT_SEPARATOR`, `ENV_PROMPT_PATH_STYLE` and
`ENV_PROMPT_SUFFIX`, all documented at the top of `lib/init-prompt.bash`. An
exported value always wins over the file, so `ENV_PROMPT=off bash` is a one-off.
A colour name the engine does not know renders that part uncoloured and says
nothing — a typo must never cost you a working terminal — and `env-prompt
--show` is what names it. `NO_COLOR`, or a `TERM` of `dumb`, keeps the layout
and drops every colour.

Two things worth knowing:

- **pyenv-virtualenv.** If you use it, `pyenv virtualenv-init` installs a hook
  that saves and restores `PS1` when an environment is activated or deactivated,
  and `go_project` deactivates one. Put
  `export PYENV_VIRTUALENV_DISABLE_PROMPT=1` in `.env.host` to stop it touching
  the prompt.
- **bash on macOS.** `setup-env.sh` adds its `source env.sh` line to
  `~/.bash_profile` there, which only a *login* shell reads, while the portable
  `~/.bashrc` is what a `bash` started inside another shell reads. That second
  shell never loads `env.sh`, so it keeps the plain fallback prompt from
  `~/.bashrc`. Source `env.sh` from `~/.bashrc` too if you want both.

When you add or rename any of these, update the matching page in `docs/` and
the index in `README.md`.
