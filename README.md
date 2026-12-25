# env

A portable shell environment for macOS and Linux (bash or zsh): machine setup,
aliases, shell setup modules, a shared SSH config and Claude Code settings,
loaded into every shell from one file. The `gu` command, its `/gu-*` Claude Code
skills and the general shell tools (`env-scan`, `env-check`, `run-py` ...) come
from [good-utils](https://github.com/amit-varde/good-utils), which setup
installs ([below](#gu-and-the-shell-tools)).

It is also built to be published safely. This repo is public, so everything in
it is account- and employer-neutral: no secrets, no company names, no internal
hostnames. The machinery that keeps it that way — scrubbing exports, an
encrypted path for host config, and a scan that runs as a pre-commit hook and
in CI — is part of the repo, not an afterthought. See [Privacy](docs/privacy.md).

Fork or clone it, then make it yours.

## Quick start

Download `bootstrap.sh` to the machine and run it. It is one standalone file and
does not need the repo to exist yet. It asks where your work directory is
(default `~/work`), offers to fork this repo into your GitHub account
([Forks](docs/fork.md)), fetches it, and sets everything up, asking before each
change:

```bash
curl -fsSL https://raw.githubusercontent.com/amit-varde/env/main/bootstrap.sh -o bootstrap.sh
bash bootstrap.sh
```

Already cloned? Run `./setup-env.sh`. Check a machine any time with `env-doctor`.
Install dev tools with `env-install` (interactive) or see [Tools](docs/setup.md#tools).
`env-install graphify` and `env-install caveman` add two AI coding tools: a code
knowledge graph with a `/graphify` skill ([graphify](docs/setup.md#graphify)) and
shorter, cheaper agent sessions ([caveman](docs/setup.md#caveman)).

`cd` into a project activates its `.venv` or `venv` and loads its `./.env`. Both
run as you: setup writes `ENV_AUTOLOAD=1` (load without asking) into your rc
file; set it to `0` to be asked first
([Project venv and .env](docs/shell.md#project-venv-and-env)).

Before your first commit, create `.blocklist.local` in the main checkout with
your own employer, project and host names, one regular expression per line
([format](docs/privacy.md#your-own-terms)). That file is what the scan checks
your commits against. Keep one per repo: it is git-ignored,
so it never travels into a linked worktree, and the scan falls back to the main
checkout's copy when the tree being scanned has none. A copy inside a worktree
wins over that fallback and is free to drift, so do not make one.

## gu and the shell tools

```bash
env-install gu            # or: ./setup-env.sh --only gu
```

That installs the Homebrew formula `amit-varde/tap/gu` (without Homebrew, the
package's own installer, under `~/.local`) and, when `claude` is present, the
Claude Code plugin `gu@good-utils`. `env-install gu --mode update` moves both to the
newest release. The pre-commit hook and the export scripts use the scanners in
that package, so the hook **refuses every commit until it is installed**.
Settings: [`config/gu.yaml`](config/gu.yaml).

## The two halves

**Set up a machine** — `bootstrap.sh` → `setup-env.sh` → `env-doctor`.
`setup-env.sh` is the only installer: shell wiring, the pre-commit hook, host
paths, dotfiles, SSH (including your host list in `~/.ssh/config.d/hosts.conf` and
`~/.ssh/perms.sh`), Claude Code settings and skills, Cursor, dev tools and
Desktop shortcuts. Every step asks first, backs up what it replaces, and is
recorded in `~/.config/env/setup-env.log`. Re-running is safe and is how you add a tool
later.

**Publish a change safely** — export, review, scan, commit.

```bash
./scripts/export-claude.sh      # scrubbed copy of ~/.claude in _review/
./scripts/export-dotfiles.sh    # scrubbed copies of your rc files in _review/
# read _review/, move keepers into claude/ and dotfiles/
env-scan                        # must report clean
env-scan-commits --conf config/identities.yaml   # author/committer identities, must report clean
```

Nothing moves from `_review/` into the repo on its own: you read it and decide.
[Privacy](docs/privacy.md) covers the whole flow, including keys and SSH host
config.

**Cut a release** — add the entry to `CHANGELOG.md` in a pull request, then run
`/gu-gh-release` in Claude Code to tag and publish it. It suggests the version from
`release.yaml`: the major is set there by hand, pull requests choose only the
minor (a feature) or the patch. Another repo pins a tag by keeping this one as a
git submodule, and audits that pin with `gu pins`.

## Docs

| Topic | What's in it |
|---|---|
| [Setup](docs/setup.md) | `bootstrap.sh` and `setup-env.sh` steps and options, supported platforms, tools, `env-doctor`, and how `env.sh` loads everything |
| [Privacy](docs/privacy.md) | What must never be committed and what enforces it: the scan, the pre-commit hook, CI, the export scrubbers, SSH host config and SSH keys |
| [Commands](docs/commands.md) | The tools in `bin/` |
| [Shell functions and aliases](docs/shell.md) | `env-install`, `pydev-install`, `go_project`, `brewup`, logging helpers, init modules, every alias |
| [SSH](docs/ssh.md) | Shared `skel/ssh/config`, per-machine overrides, the local host list, keys, `/env-ssh` |
| [Cursor](docs/cursor.md) | `cursor-ide` (open in IDE mode) and `cursor-sync` (shared settings) |
| [Claude Code](docs/claude-code.md) | Shared `skel/claude/settings.json`, Code Mode default, local opt-out, permissions, sandbox, and `env-doctor` checks |
| [Claude Code skills](docs/claude-skills.md) | The skills env ships in `skel/claude/skills/`, and the `/gu-*` skills that come with the gu plugin |
| [Claude model routing](docs/claude-model-routing.md) | The optional model routing rule in `skel/claude/rules-available/`, the subagent default model, and what can and cannot actually pin a model choice — all off by default |
| [Claude pull request review](docs/claude-review.md) | The reusable review workflow in `.github/workflows/claude-review.yml`, the caller each repo copies from `.github/caller-templates/claude.yml`, and how it gates a merge |
| [GitHub repo settings](docs/github.md) | Branch protection as config: the rulesets in `config/branchset_rules.yaml`, applied with good-utils' `gh_ruleset.sh` |
| [Forks](docs/fork.md) | Fork the repo from `bootstrap.sh`, and `/gu-gh-fork-sync` to pull the original's changes into your fork or send yours back, always through PRs |
| [Worktree flow](docs/worktree-flow.md) | Create a worktree, work in it, PR, merge and clean up; for Claude Code, Cursor and VS Code users |
| [Customize](docs/customize.md) | Which file to edit to make it yours, and what to change first |

## Layout

| Path | Contents |
|---|---|
| `env.sh` | The one file your shell sources |
| `release.yaml` | The version scheme `/gu-gh-release` reads. At the root because gu looks for it there |
| `config/` | Everything you edit to configure env: `env.conf` (where the repo lives, `ENV_REPO`, `ENV_BRANCH`, `ENV_UPSTREAM`, and the `DOTFILE_*` globs; the one place to change when you fork), `install.yaml` (which files setup copies into your home directory), `gu.yaml` (where the gu package comes from and the release CI is pinned to), `identities.yaml` (who may author commits) and `branchset_rules.yaml` (the rulesets, [GitHub repo settings](docs/github.md)) |
| `bootstrap.sh` | Entry point: asks for `WORK`, fetches the repo, runs `setup-env.sh` |
| `setup-env.sh` | The installer: pre-commit hook, shell rc, SSH, Claude Code, Cursor, dotfiles, tools and shortcuts |
| `skel/` | What is copied into your home directory: `dotfiles/`, `ssh/`, `claude/` and `cursor/`, one row each below |
| `tools/` | `install.sh` orchestrator + `install_<name>.sh` per tool (macOS and Linux), each able to install, update or reinstall; shell: `env-install`, `pydev-install`. `install_aihero_scripts.sh` is the outsider: it installs five AI Hero skills into another repo, not onto this machine ([Tools](docs/setup.md#tools)) |
| `tests/` | Standalone bash scripts, each in a throwaway `HOME` and `WORK` with no network, except `check-common-drift.sh`, which clones [good-utils](https://github.com/amit-varde/good-utils) (or reads the checkout named by `GOOD_UTILS_DIR`) and keeps the shared functions of `lib/common.bash` identical there. `check-helper-drift.sh` keeps `bootstrap.sh` honest, `test-check-common-drift.sh` covers where the good-utils copy comes from; the rest cover the tool manifest, the Claude skill copies, `test-install-files.sh` (setup copies files and links nothing), `test-gu-pkg.sh` (env finds the published `gu`, and a missing scanner refuses a commit), `test-dotfile-include.sh` (the dotfile-variant block, under bash, zsh and tcsh), `test-prompt.sh` (the prompt's colour escaping, in both dialects and in real interactive shells through a pty), `test-yaml-subset.sh` (the one yaml parser, with and without lists), `test-claude-rules-link.sh` (the optional model-routing rule: off unless asked for, the copy as the on/off switch, `claude/rules/` never tracked, and each state reported by `env-doctor`), `test-ruleset.sh` (env's own ruleset file), `test-install-gu.sh` (the gu installer, with a fake `brew` and `claude`), `test-install-aihero-scripts.sh` (five AI Hero skills into another repo, with a fake `npx`), `test-install-graphify.sh` and `test-install-caveman.sh` (the graphify and caveman installers, with fake `uv`, `pipx`, `node` and `npx`), the bootstrap prompts and the Cursor shortcut ([CI](docs/setup.md#ci)) |
| `bin/` | Commands, on `PATH` |
| `lib/` | Shell modules (`init-*.bash` load automatically, `init-prompt.bash` among them), and shared libraries: `common.bash`, `install-files.bash` (copies files into your home directory), `gu-pkg.bash` (finds the installed gu package), `yaml-subset.bash` (the one yaml parser) |
| `scripts/` | The publishing side: `export-*` scrubbers and `install-ssh-keys.sh`; `fetch-gu.sh` (the scanners for CI) and `shell-files.sh` (what CI lints) |
| `skel/ssh/` | Shared SSH config installed into `~/.ssh`: `config` (an explicit index), `config.d/` (templates; plaintext host files git-ignored), `pubkeys/*.pub` published on purpose, and `perms.sh` |
| `skel/dotfiles/` | `zshrc`, `bashrc`, `cshrc`, `vimrc`, `gitconfig.template` and `alias` (aliases and small functions; copied to `~/.config/env/aliases`, which `env.sh` sources last). The installed copies also carry a generated block that sources your own `~/.alias*`-style files (`DOTFILE_*` in `config/env.conf`) |
| `skel/cursor/` | Shared Cursor settings, extension list and project rules (`cursor-sync` applies them) |
| `skel/claude/` | Claude Code user settings, Code Mode default, and skills (copied into `~/.claude`; see [Claude Code](docs/claude-code.md)) |
| `docs/` | These docs |
| `.github/` | CI, the reusable [Claude pull request review](docs/claude-review.md) workflow, and `caller-templates/`, the file a repo copies to turn it on |

## Privacy rules baked in

- Private keys are not stored in this repo. `scripts/install-ssh-keys.sh` reads them from 1Password and writes `~/.ssh/id_<type>`, matching by fingerprint and refusing a mismatch. The scan fails on key headers.
- Host-specific SSH config lives in `~/.ssh/config.d/hosts.conf`, outside the repo. Plaintext `skel/ssh/config.d/*.conf` is git-ignored. Setup writes a starter `hosts.conf` only when that file is missing.
- Prefer a fresh key per employer/account (`ssh-keygen -t ed25519 -C ""`): one public key reused everywhere lets anyone correlate your accounts.
- Credentials belong in a secrets manager or the OS keychain, not in rc files or `settings.json` `env`.
- Never copy: `~/.claude.json`, `.credentials*`, `projects/`, `history`, `todos/`, `shell-snapshots/`, `statsig/`, MCP configs containing tokens.
- Machine- and employer-specific shell settings go in `~/.zshrc.local`, `~/.bashrc.local` or `~/.cshrc.local`, which the committed rc files source and which are never committed.
- Your own dotfile variants — `~/.alias`, `~/.aliases`, `~/.alias.local`, `~/.company.alias`, `~/.exports`, `~/.functions`, `~/.path` — are sourced by the installed rc files from the `DOTFILE_*` globs in `config/env.conf` ([details](docs/setup.md#your-own-dotfile-variants)).
- Per-employer git identity: use `[includeIf "gitdir:~/work/<employer>/"] path = ~/.gitconfig-<employer>` instead of one global email.
