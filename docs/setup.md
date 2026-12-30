# Setup

[← README](../README.md)

## Install

Download `bootstrap.sh` to the machine and run it. It is a single standalone file:
it does not need the repo to exist yet.

```bash
curl -fsSL https://raw.githubusercontent.com/amit-varde/env/main/bootstrap.sh -o bootstrap.sh
bash bootstrap.sh
```

If you forked it to a private repo, a plain `curl` will not work there; use `gh`
(or the Raw / Download button on GitHub) instead:

```bash
gh api repos/<owner>/env/contents/bootstrap.sh \
  -H 'Accept: application/vnd.github.raw' > bootstrap.sh
```

It asks, in order (Enter accepts the `[default]`):

1. **Work directory (`WORK`)**, default `~/work`. Use any path you like: `~` is
   expanded, spaces are fine, and it is created after you confirm. A path that is
   a file is refused.
2. **Where the repo lives**, default `<WORK>/env`. An existing clone is reused; a
   non-empty folder that is not a clone is never touched.
3. **GitHub repo and branch**, default `amit-varde/env` and `main`.
4. A summary and `Proceed? [Y/n]`. Answering `n` changes nothing.
5. After GitHub login: **fork it into your own GitHub repo?** Default yes, unless
   you own the repo; then the fork's owner and name. A fork gets the original as
   its `upstream` remote, with pushing to it disabled ([Forks](fork.md)).

Then it checks `git`, `curl`, `sqlite3` and `gh` (offering to install what is
missing), gets GitHub access, clones the repo and runs `setup-env.sh` with your
answers, so `WORK` is not asked twice. Access order: an existing `gh` login, then
`gh auth login`, then a token (`GITHUB_TOKEN`, or pasted when asked; used for that
one clone and never written to disk), then an anonymous clone for a public repo.
Without `git` it falls back to a tarball download.

| `bootstrap.sh` option | Effect |
|---|---|
| `-y`, `--yes` | Accept every default; ask nothing |
| `--work PATH`, `--dir PATH` | Answer questions 1 and 2 on the command line |
| `--repo OWNER/NAME`, `--branch NAME` | Use a fork or another branch |
| `--fork`, `--no-fork`, `--fork-org ORG`, `--fork-name NAME` | Fork into your account (or an organization) without asking, or clone the original. `-y` alone never forks ([Forks](fork.md)) |
| `-- ARGS...` | Pass the rest to `setup-env.sh`, e.g. `-- --skip tools` |
| `ENV_REPO_URL` | A full git URL or path instead of `github.com/<ENV_REPO>` (a mirror, or for testing) |

Already have a clone? Run `./setup-env.sh` (or `./bootstrap.sh`) from inside it.
`setup-env.sh` loads `lib/common.bash` and will not run as a lone downloaded file.

`setup-env.sh` asks before each step, backs up any real file or folder it
replaces (`<file>.bak-<timestamp>`, then `-1`, `-2` if that name is taken), and
is safe to re-run. A link it replaces with a copy is named in the change log (`~/.setup-env.log`); what it pointed at is left where it is.
Skill backups go to `~/.claude/skills-backup/`, not `~/.claude/skills/`, where
Claude would load them as duplicate skills (`env-doctor` warns about any left there).

**Copies, not links.** Nothing setup leaves in your home directory points into
the repo, so moving or deleting the checkout breaks nothing but the
`source <repo>/env.sh` line. Which files are copied, and how, is in
[`config/install.yaml`](../config/install.yaml). What was copied is recorded in
`~/.config/env/installed.tsv` (with `$XDG_CONFIG_HOME` honoured, or set
`ENV_STATE_FILE`), and that record decides what a re-run does:

| Your copy | What setup does |
|---|---|
| matches the repo | nothing |
| unchanged since it was installed, repo is newer | updates it |
| edited since, or never installed by setup | keeps it; replaces it only if you say yes (backup kept). An optional file of your own is never replaced |
| a link an older setup made | replaces it with a copy; a linked folder is copied, then swapped |
| a link of your own | leaves it, and warns |

So a change in the repo reaches this machine when you re-run setup (`env-doctor`
says which copies are older). An edit to a copy stays on this machine until you
bring it back. `env-reconcile` reads the install record and says which edits
should: a copy you changed while `skel/` is still what was installed is an
import (`env-reconcile --import` writes those into this checkout). A copy you
did not change, with a newer repo file, is kept as the repo's. Both sides
changed is a conflict and is not written. SSH host files (`config.d/`, except
the templates) are never imported; they stay on the machine. The dotfile block setup writes into the rc
files is ignored, and a copy the secret scan would flag is reported and not
written. Delete the record and every differing file counts as yours.

**Run from a git worktree.** `setup-env.sh` reads repo files from the checkout it
sits in, and copies files from it. The one thing that names the repo, the
`source <repo>/env.sh` line in your rc file, names the **main** worktree: one
under `<repo>/.claude/worktrees/<name>` is deleted by `gu worktree --cleanup` as
soon as its PR merges ([worktree flow](worktree-flow.md)). A run from a worktree
says so, so you know the copies hold that branch's files.

| Option | Effect |
|---|---|
| `-y`, `--yes` | Accept every default without prompting |
| `-w`, `--work PATH` | Work directory; skips the `WORK` question. The repo defaults to `<work>/env` |
| `-d`, `--dir PATH` | Where the repo lives |
| `--only LIST`, `--skip LIST` | Run only, or leave out, these comma-separated steps |
| `--tools LIST` | Dev tools to act on, e.g. `--tools gh,pyenv`, or the keywords `missing`, `installed`, `all` (names: `tools/install.sh --list`) |
| `--tools-mode MODE` | `install` (default), `update` or `reinstall` for those tools ([details](#modes)) |
| `--allow-destructive` | Let `--tools-mode reinstall` rebuild `pyenv`, `python`, `nvm`, `oh_my_zsh` and `homebrew` ([details](#reinstalling-and-what-it-costs)) |
| `--authorize-keys` | In the `ssh` step, append `skel/ssh/pubkeys/*.pub` to `~/.ssh/authorized_keys`. Off by default: it grants login to whoever holds the matching private keys. Create those files with `scripts/export-ssh-pub.sh` |
| `--list-steps` | Print the step names |
| `ENV_REPO`, `ENV_BRANCH`, `ENV_DIR` | Environment overrides for the repo, branch and location. The committed defaults live in `config/env.conf` |

| Step (`--only` name) | What it does |
|---|---|
| Prerequisites (`prereqs`) | Checks `git`, `curl`, `gh`, `sqlite3`; offers to install them (brew / apt / dnf / yum / pacman; `gh` from its release tarball on Linux) |
| Repo (`repo`) | Clones via `gh` (logs in if needed), or pulls an existing clone. In a clone of a fork it adds the original as the `upstream` remote, with pushing disabled |
| Pre-commit scan (`hooks`) | Installs a git pre-commit hook that runs `env-scan --staged`, so a commit carrying a secret, an absolute home path or a term from `.blocklist.local` is refused, and so is every commit while `env-scan` is not installed. A hook written by this step before is replaced without asking ([Privacy](privacy.md#the-two-gates)) |
| `.env.host` (`host`) | Creates per-machine paths (`WORK`, `DL`, `DOCS`, `EDITOR_APP`) |
| Dotfiles (`dotfiles`) | Installs the portable `~/.zshrc`, `~/.bashrc` and `~/.cshrc` as copies. Each sources its own `~/.<name>.local` last, which is where employer and machine settings go and is never committed. An existing file that differs is only replaced if you say so, and is backed up first. The blocks setup adds to these files do not count as a difference, and are carried over when a file is replaced. Then writes the [dotfile-variant block](#your-own-dotfile-variants) into each of those rc files. Also optional (default no): copies `~/.vimrc` and creates `~/.gitconfig` from the template, each only when you have none. Copies the [aliases](shell.md#aliases-skeldotfilesalias) to `~/.config/env/aliases` without asking |
| Shell (`shell`) | Adds `source <repo>/env.sh` to your login rc (`~/.zshrc` or `~/.bashrc`) and also to `~/.bashrc` when that file exists, so a non-login bash loads it. For a macOS bash login, `~/.bash_profile` only sources `~/.bashrc`. Each gets with `ENV_AUTOLOAD=1` above it ([Project venv and .env](shell.md#project-venv-and-env)); a block from an older setup gets that line, and a value you set is kept. Runs after `dotfiles` for that reason |
| SSH (`ssh`) | Copies `skel/ssh/config` to `~/.ssh/config`, or to `~/.ssh/config.env` with an `Include config.env` added to a config of your own; makes `~/.ssh/config.d` a real folder; writes your user/key to `~/.ssh/config.d/local.conf`; copies `~/.ssh/perms.sh`; copies `skel/ssh/config.d/hosts.conf.template` to `~/.ssh/config.d/hosts.conf` when that file is missing. With `--authorize-keys`, also appends `skel/ssh/pubkeys/*.pub` to `~/.ssh/authorized_keys` ([Privacy](privacy.md#ssh-host-config)) |
| Claude Code (`claude`) | Copies `skel/claude/settings.json` and every skill in `skel/claude/skills/` into `~/.claude`; offers the model routing rule (default no). A `~/.claude` that is still a link to `skel/claude/` is made a real folder if you say so. Shared settings enable [Code Mode](claude-code.md) in terminal `claude` by default |
| gu (`gu`) | Installs the published `gu` if missing: the command-line tools (`brew install amit-varde/tap/gu`, or the release installer) and the Claude Code plugin `gu@good-utils`, from the names in `config/gu.yaml` ([gu](setup.md#gu)) |
| Cursor (`cursor`) | Runs `cursor-sync apply` (settings copy, extensions) and warns if Cursor will start in Agents mode. Then asks (default yes) about Cursor and VS Code layout: terminals in the editor, Cmd+T, minimap, preview tabs, startup editor, autosave, Markdown preview, format on save, and Claude Code in the right sidebar. VS Code then asks Preferred VS Code AI plugin (`copilot` | `claude` | `chatGPT`, default `claude`) ([details](cursor.md)) |
| Tools (`tools`) | Pick from a numbered menu: `m` missing, `u` update installed, `a` reinstall all, `0` none, or tools by number or name. Or pass `--tools` with `--tools-mode`. Nothing changes unless you choose it ([details](#tools)) |
| Desktop shortcuts (`shortcuts`) | Optional (default no): runs `create-work-shortcuts` ([details](#desktop-shortcuts)) |
| Health report (`doctor`) | Runs `env-doctor` |

### Re-running, the change log and the tool manifest

`setup-env.sh` is safe to re-run at any time. Each step changes only what is missing,
so to add a tool you skipped the first time, run it again and pick it in the tools
step (or `./setup-env.sh --only tools --tools <name>`). To update what is already
there: `./setup-env.sh --only tools --tools installed --tools-mode update`.

Two files in `${XDG_CONFIG_HOME:-~/.config}/env/` record what happened:

- **`setup-env.log`**: one dated line per change (`INSTALLED gh version=…`, `LINK …`,
  `BACKUP …`, `SHELL …`, `REPO cloned …`, start and end of each run). Use it to see
  which tools were installed when.
- **`setup-env.manifest`**: one line per dev tool, `<tool>:<version>:<Y|N>`
  (`Y` = installed). It is rewritten at the end of every run.

Older setups kept both as `~/.setup-env.log` and `~/.setup-env.manifest`. The next
run (or tool install) moves each one once. The move never overwrites: when the
old and new file both exist and differ, both are kept and setup warns.

`bin/env-toolcheck.sh` compares the manifest with the machine and marks `DRIFT` where
they disagree (a tool recorded as installed that is gone, or the reverse). Exit 1 on
drift. `env-toolcheck.sh --reset` rebuilds the manifest from a fresh check of every
tool, so the manifest matches the machine.

Choosing a tool that is already installed runs its installer, which leaves a present
tool alone. A real reinstall is not offered yet.

## Your own dotfile variants

Everything `env` keeps of its own is in `~/.config/env/` (`$XDG_CONFIG_HOME/env`).
Put your own aliases and exports there: `.alias`, `.aliases`, `.alias.local`,
`.aliases.work`, `.company.alias`, `.aliasd`, `.exports`, `.functions`, `.path`.
`env.sh` sources every one it finds in an interactive bash or zsh, after the
repo's aliases and before a project's venv and `./.env`. In your home folder,
`env` only adds `ENV_AUTOLOAD` and `source` lines to your rc files.

**Settings for `env` itself** (`ENV_PROMPT`, `WORK`, `ENV_DOTFILES_OFF`, ...) go
in `~/.config/env/settings.sh`. It is optional, and `env.sh` reads it before the
modules that use those settings, so a value set in a dotfile variant is too late
for them.

**Coming from an older setup:** files such as `~/.exports` or `~/.alias` are no
longer loaded. `setup-env.sh --only dotfiles` and `env-doctor` name each one; move
it yourself (`mv ~/.exports ~/.config/env/`).

**The globs live in `config/env.conf`**, as one `DOTFILE_*` list per family (alias,
profile, env/exports, functions/path), plus `DOTFILE_EXCLUDE` and
`DOTFILE_SKIP_SUFFIX`. That file is the only place to change them:

```bash
$EDITOR config/env.conf          # edit the DOTFILE_* lists; bash and zsh pick it up in a new shell
./setup-env.sh --only dotfiles   # csh and tcsh: rewrite the block in ~/.cshrc
```

csh and tcsh cannot source `env.sh`, so the `dotfiles` step writes the loading
code, with the globs baked in, to `~/.config/env/dotfiles.csh`. `~/.cshrc` gets
`setenv ENV_AUTOLOAD 1` and one `source` line. Your own `~/.cshrc.local` line
stays last. The same step removes the block that older setups wrote into
`~/.zshrc` and `~/.bashrc`; an rc file that does not source `env.sh` yet keeps it.

Things worth knowing:

- **Order** is the `config/env.conf` order, alphabetical within a glob, and every
  `.local` match last, so `.alias.local` still wins over `.alias`.
- **Only a regular file you own is sourced.** A file that is group- or
  world-writable is skipped: it would otherwise run as you at every login, which
  matters on a shared or NFS home. `env-doctor` names anything skipped and why.
- **Debris is ignored**: editor swap files, `*.bak-<timestamp>` copies (which
  `setup-env.sh` itself writes), `*.gpg`, and the rc files and `~/.env.host`,
  which are already sourced by something else.
- **Write `.*.alias`, not `*.alias`.** A shell glob's `*` never matches a
  leading dot, so `*.alias` would match `notes.alias` and miss `.company.alias`.
- **`ENV_DOTFILES_OFF=1`** skips all of them for one shell, which is the
  quickest way to tell whether one of your own files is behind a problem.
- **The csh block** has two limits it cannot avoid: it
  cannot test for a group- or world-writable file, and its `foreach` splits on
  whitespace with no way to quote, so with a space in `$HOME` it sources nothing
  rather than source a wrong path. bash and zsh have neither limit.
- `./scripts/export-dotfiles.sh` exports these files too, not just the rc files,
  since they are the ones most likely to hold employer aliases and hostnames.

## Checking a machine

`env-doctor` is a read-only report: the shell line and `PATH`, `.env.host` and
`WORK`, the fork's `upstream` remote and how far behind it is (from the last fetch), prerequisites, `~/.claude` settings and skills (each `SKILL.md` needs a
`name` and `description`), [Claude Code](claude-code.md) Code Mode flag and `claude` CLI version, the copies under `~/.ssh` and their permissions, Cursor settings and
IDE mode, Desktop shortcuts, and which dev tools are installed. Each `warn` or
`FAIL` line says how to fix it. It exits 1 only when something is broken (`-q`
prints just the problems).

## CI

`.github/workflows/ci.yml` runs on every push to `main` and every pull request,
in three jobs.

env holds no copy of `gu`, so the **scan** and **tests** jobs first run
`scripts/fetch-gu.sh`, which clones the good-utils release named in `config/gu.yaml`
(`ci.ref`) and puts its tools on `PATH`. Raise `ci.ref` to adopt a new release.

**scan** (Ubuntu) runs `env-scan` over the whole tree, then
`env-scan-commits` over the commits the push or pull request adds. Because
this repo is public, this is the job that matters most: it is what still catches
a secret or an internal name committed with `git commit --no-verify`. Your own
blocklist terms are git-ignored and so invisible to CI unless you add them as a
repository secret named `ENV_BLOCKLIST`; the job says so when it is missing. See
[Privacy](privacy.md#your-own-terms).

The second scan reads commit metadata rather than files, because `env-scan`
cannot see who authored a commit — the blind spot that let an employer's work
address into this repo's history in the author field. It checks author and
committer against `config/identities.yaml` and the message against the blocklist, and
it checks only the range, so it never goes red over commits that are already
published. The identity half needs no secret, so it runs on a fork's pull
request too. This job checks out with `fetch-depth: 0`, because a range against
a base commit that is not in the clone cannot be resolved. See
[Privacy](privacy.md#the-scan-that-reads-commits-not-files).

**lint** (Ubuntu) parses every tracked shell file with `bash -n`, then runs
`shellcheck --severity=error` over that same list — not over a list of
directories. `scripts/shell-files.sh --lint` is that gate, and there is no
list to update when a shell file is added. Run it with no arguments to see
what CI will check:

```bash
./scripts/shell-files.sh
```

A tracked file counts as shell when it says so itself: a shebang naming `bash`
or `sh`, a `.sh` or `.bash` name, or a `# shellcheck shell=<dialect>` directive
in its first ten lines (already how this repo declares the dialect of a file
that is sourced and so has no shebang, such as `lib/*.bash` and
`skel/dotfiles/bashrc`). Each file is then checked as the dialect it declared, so an
extensionless file with no shebang is never guessed at.

Four files are excluded, each with its reason beside it in
`scripts/shell-files.sh` — the only place either gate carves anything out:
`skel/dotfiles/cshrc` (tcsh), `skel/dotfiles/vimrc` (vim script), `skel/dotfiles/zshrc` (zsh,
which shellcheck has no dialect for; `tests/test-env-load.sh` parses it with
`zsh -n` instead) and `config/env.conf` (parsed as `KEY=value` by `env_conf_get`,
never sourced, so linting it as shell would assert the opposite of its
contract), plus `*.awk`.

The gate is pinned at `error` on purpose: the tree still carries older style
warnings, and a gate that is red from the start gets ignored. Raising it to
`warning` means triaging those first.

To run the same gate before you push, install the linter with `env-install
shellcheck`, then:

```bash
./scripts/shell-files.sh --lint
```

**test** (Ubuntu and macOS, both to completion even if one fails) runs:

- `tests/check-helper-drift.sh` — the helpers `bootstrap.sh` carries must match
  `lib/common.bash`, and its built-in `ENV_REPO` must match `config/env.conf`
- `tests/check-common-drift.sh` — every function that is both in
  `lib/common.bash` and in the trimmed copy that
  [good-utils](https://github.com/amit-varde/good-utils) ships must be
  identical, and the libraries env copies whole (`term-colors`, `main-checkout`,
  `yaml-subset`) must not differ at all. `tests/common-drift.yaml` holds where
  good-utils is, which functions may differ on purpose and how many must be
  shared. It clones good-utils (public, no token), so this one test uses the
  network, and a change to good-utils `main` can turn env's build red. To compare
  with a checkout instead, or with no network:
  `GOOD_UTILS_DIR=<path> tests/check-common-drift.sh`
- `tests/test-check-common-drift.sh` — where the check above gets good-utils
  from, against a local stand-in, with no network
- `tests/test-shell-files.sh` — the guard on the lint gate. CI calls
  `scripts/shell-files.sh --lint`, so a file it stops naming stops being linted
  and nothing goes red. This checks that the files that used to fall between the
  two steps are named, that each documented exclusion is not, and that no tracked
  file carrying a `bash` or `sh` shebang is left out
- `tests/test-prompt.sh` — the prompt's colour escapes. An unguarded escape in
  `PS1` does not fail: the shell starts, then mis-counts the cursor column, and
  the first command line long enough to wrap overwrites itself, with nothing on
  screen pointing at the prompt. So the default string is asserted byte for
  byte in both dialects *and* from both interpreters (the two shells disagree
  about some parameter expansions), every bash `\[` is matched to a `\]` with no
  escape outside a pair, the zsh string is checked to carry no raw escape and no
  `%{` to mis-pair, and both are then run in a real interactive shell through a
  pty — the only way to prove bash 3.2, which macOS still ships, consumes the
  guards rather than printing them. It also checks that a bad colour name in
  `.env.host` leaves a usable prompt and prints nothing, and that
  `bin/env-prompt` validates before it writes
- `tests/test-yaml-subset.sh` — `lib/yaml-subset.bash`, the one yaml parser
  here, reads its subset exactly, with and without lists, and refuses every line
  outside it. env's own settings files are parsed too
- `tests/test-ruleset.sh` — `config/branchset_rules.yaml`, read from the payload the
  package's `gh_ruleset.sh` would send: the trunk takes changes through pull
  requests, every required status check is a real `ci.yml` job, no ruleset has a
  bypass actor or targets pushes, and the commented naming patterns still accept
  and refuse the names they should
- `tests/test-install-gu.sh` — `tools/install_gu.sh` with a fake `brew`,
  `claude` and `curl`: install, re-run, update, a half-done install, no
  `claude`, setup's `gu` step, and `skel/claude/settings.json` agreeing with
  `config/gu.yaml`
- `tests/test-install-graphify.sh` — `tools/install_graphify.sh` with fake `uv`,
  `pipx`, `graphify`, `claude` and `python3`: a fresh install, a re-run that
  changes nothing, an install killed between the package and the skill, no
  `claude`, update, reinstall, pipx with a Python that is too old, neither
  installer, a failing installer, and a package that is not on `PATH` afterwards
- `tests/test-install-caveman.sh` — `tools/install_caveman.sh` with fake `node`,
  `npx` and `caveman`: the exact `npx` command, an installed caveman left alone,
  update and reinstall, the Node 22.13 floor (including `8.19` against `22.13`),
  no terminal (exit 3), a failing `npx`, and `--dry-run` with no Node
- `tests/test-env-reconcile.sh` — `env-reconcile` judges recorded copies: a
  local edit is imported without the dotfile block, a newer repo file is kept,
  both sides changing is a conflict, a home path or a token is not written,
  and an SSH host file is never imported
- `tests/test-install-files.sh` — setup copies files and links nothing: a fresh
  install, kept edits, updates and retired files, every link of the old layout
  turned into a copy (a swap killed part way included), links and an ssh config
  of your own, and `env-doctor`, `/env-ssh` and `cursor-sync` against the result
- `tests/test-install-aihero-scripts.sh` — `tools/install_aihero_scripts.sh`
  installs, updates, reinstalls and uninstalls five AI Hero skills in a
  target repo. A fake `npx` records the command, so nothing is downloaded.
  A skill whose lock names a different source is refused, and `--dry-run`
  writes nothing
- `tests/test-install-git.sh` — `tools/install_git.sh` on macOS must install
  Homebrew's git even when the failing Xcode stub is the `git` on `PATH`, where
  the shared `install_formula` helper would call it already installed. A fake
  `brew` and `uname` stand in, so nothing is installed. A second run changes
  nothing, `--update` and `--reinstall` call the right `brew` command, and
  `tools/detect.sh` ignores the stub
- `tests/test-setup-env-tools.sh` — the tool manifest, the change log,
  `env-toolcheck.sh` and `--tools`, in a throwaway `HOME`
- `tests/test-alias.sh` — every function `skel/dotfiles/alias` defines is cleared of
  any same-named alias first, and the whole file still loads under `zsh` and
  `bash` when those names are already aliased. zsh expands aliases at *parse*
  time, so without that an alias you already have turns a function definition
  into a parse error that aborts the rest of the file and silently costs you
  every alias below it
- `tests/test-clean-temp-files.sh` — `clean-temp-files` removes whatever matches
  under `zsh` and `bash`, even when the other patterns match nothing, prints
  nothing, leaves shell options alone and spares directories, hidden files other
  than `*~` and everything below `.`
- `tests/test-clean-bak-files.sh` — `clean-bak-files` removes `*.bak` and
  `*.bak-*` files in `.`, hidden ones too, under `zsh` and `bash`, even when
  the other pattern matches nothing, and spares directories and everything
  below `.`
- `tests/test-local-env.sh` — an interactive `zsh` or `bash` sources typical
  home Unix env files when they exist, sources `./.env` at start and after
  `cd`, prints `loading local .env at <pwd>`, leaves a directory without
  `.env` silent, and does not load `.env` from a non-interactive `env.sh`
- `tests/test-gu-aliases.sh` — every `gu-*` and `wt*` alias names a command the
  installed gu has; `gu-update-all` fast-forwards only what can be, and changes
  nothing without a yes; `env.sh` loads your copy of the aliases when there is
  one, else the repo's file
- `tests/test-env-install.sh` — `env-install` under `zsh` and `bash` with a fake
  `tools/install.sh`: tool names and shorthands become installer options, alone
  or mixed with options, the value after `--tool` or `--mode` is left as it is,
  and the installer's exit status comes back
- `tests/test-env-load.sh` — `env.sh` and every `lib/init-*.bash` load cleanly
  under `zsh` and `bash`: no stderr, `BU` and `PATH` set, the last function in
  `lib/common.bash` and the last alias in `skel/dotfiles/alias` both defined (the proof that
  nothing aborted partway), every module's effect present, re-sourcing (`so`)
  leaves `PATH` and `MANPATH` unchanged, and the whole chain still loads when
  all 64 function names it defines are already aliases. It also parses every
  file a login sources with *both* `bash -n` and `zsh -n`, since neither parser
  rejects everything the other does
- `tests/test-gu-pkg.sh` — `lib/gu-pkg.bash` finds the published tools
  (`GU_PKG_DIR`, then `PATH`, then `bin_dirs`), the pre-commit hook refuses a
  commit when `env-scan` is missing,
  and only dead skill links into this repo are deleted. Fake tools stand in, so
  `gu` need not be installed
- `tests/test-claude-skill-links.sh` — `setup-env.sh`'s claude step copies every
  skill and helper kit into `~/.claude/skills` and links nothing, keeps your own
  links and edits, removes dead links to retired skills, and `env-doctor` FAILs a
  missing helper kit and flags a leftover `*.bak-*`. Its second half runs setup
  from a linked worktree and removes the worktree: what was installed still
  works, and a link an older setup left into one becomes a copy
- `tests/test-backup-names.sh` — two backups of one file in the same second get
  `.bak-<timestamp>` and `.bak-<timestamp>-1`, so the second never overwrites
  the first (`backup()` in `lib/common.bash`, `install_file()` in `lib/install-files.bash`)
- `tests/test-export-ssh-pub.sh` — `scripts/export-ssh-pub.sh` writes exactly one
  file per key at `skel/ssh/pubkeys/<user>.<host>.<label>.pub`, scrubs the original
  `user@host` comment, never reads or writes a private key, sanitizes every field
  so the three can be split apart again, reports `unchanged` on a re-run and
  `updated` for a rotated key, skips a file that is not a public key, and refuses
  the old bare label argument instead of writing it as a `<user>` field
- `tests/test-env-ssh-keys.sh` — the `/env-ssh` skill's key commands: `adopt-keys`
  refuses and names its replacements, `export-keys` is a dry run until `--apply`
  and then **copies** through `scripts/export-ssh-pub.sh` (the source stays a
  regular file in `~/.ssh`, never a link), `release-keys` turns a leftover link
  back into a regular file at mode 644 and says plainly that it cannot recover
  one whose target is already gone, and no private key is read, moved or exported
- `tests/test-doctor-repo-kind.sh` — `env-doctor` reports a clone, a submodule
  (whose `.git` is a file) and a plain copy correctly, and does not take a copy
  inside another repo for a clone
- `tests/test-main-checkout.sh` — setup and `env-doctor` share one answer for
  whether a path is the main checkout
- `tests/test-bootstrap.sh` — `bootstrap.sh`'s prompts through a pseudo-terminal
  against a local bare repo and a fake `gh` (needs `expect`)
- `tests/test-editor-terminal.sh` — setup asks (default yes) and applies Cursor and VS Code layout defaults (terminals in the editor, Cmd+T, minimap, preview tabs, startup editor, autosave, Markdown preview, format on save, Claude Code in the right sidebar, VS Code AI plugin for the right pane), keeps comments, and a re-run changes nothing
- `tests/test-create-cursor-shortcut.sh` — macOS only
- `./setup-env.sh -y --skip repo,tools` twice into a temporary `HOME` whose path
  contains a space, then `env-doctor`. Twice, because the second run must be a
  no-op rather than a second set of changes. `repo` is skipped because the
  checkout already is the repo, and `tools` because it would install Homebrew
  and friends onto the runner

The tests that need the scanners or the ruleset tool use the installed gu
package. Without one, run `scripts/fetch-gu.sh`, which clones the release CI
uses and prints the `GU_PKG_DIR` and `PATH` to set.

`tests/test-alias.sh`, `tests/test-clean-temp-files.sh`,
`tests/test-clean-bak-files.sh`, `tests/test-local-env.sh`,
`tests/test-env-install.sh` and `tests/test-env-load.sh` need `zsh`, which the
workflow installs on the Linux runner (macOS has it as the default shell). All
skip their zsh half when `zsh` is missing and no `CI` variable is set, so a
developer without zsh can still run them — but when `CI` is set a missing zsh is
a failure, because a quietly skipped half is the gap these were written to close.

Every test builds its own `HOME`, `WORK` and git repos under its own temporary
directory and puts fakes for `gh`, `ssh` and `curl` on `PATH`. Nothing outside
that directory is touched and nothing reaches the network. They also pin `BU` to
the checkout under test: `env.sh` exports `BU` into every configured shell, so
without that a developer running the tests from their own shell would silently
test a different checkout.

## Supported platforms

| Platform | Status | Notes |
|---|---|---|
| macOS (Apple silicon or Intel), zsh or bash | Supported | Developed here (macOS 26, zsh). `/bin/bash` is 3.2, so scripts avoid bash 4 features |
| Ubuntu / Debian (`apt`) | Supported | Checked in CI |
| RHEL, Rocky, Alma, Fedora (`dnf`/`yum`) | Supported | Checked on RHEL 8.9 (bash 4.4). `gh` has no default package there: the installer uses the official release tarball in `~/.local` |
| Arch (`pacman`) | Best effort | Package install only; not checked |
| tcsh / csh login shells | Not supported | `env.sh` needs bash or zsh. Hosts that have tcsh installed still use bash as the login shell; if yours does not, run `bash` first or set bash as the login shell |

Linux hosts often have no `sudo`. The installers print what is missing and use
user-space installs (under `~/.local`, `~/.nvm`, `~/.pyenv`) where they can,
instead of failing.

## How it loads

`env.sh` is the only file your shell sources. In order:

| # | Loads | Purpose |
|---|---|---|
| 1 | `$BU` | Set to the repo path; used by every script |
| 2 | `bin/` | Added to `PATH` (via `path_prepend`, so re-sourcing never duplicates it) |
| 3 | `lib/common.bash` | Shared functions (`info`, `warn`, `editor_open`, ...) and color variables from `lib/term-colors.bash` |
| 4 | `.env.host` | Per-machine paths (not in git) |
| 5 | `lib/init-*.bash` | Every module, picked up automatically |
| 6 | `~/.config/env/aliases`, else `skel/dotfiles/alias` | Aliases, plus `so` |
| 7 | Your dotfile variants (interactive shells) | [Your own dotfile variants](#your-own-dotfile-variants) |
| 8 | The project's venv and `./.env` | [Shell](shell.md) |

## Tools

`tools/` holds dev-tool installers adapted from
[env-kit](https://github.com/amit-varde/env-kit), for macOS and Linux.

| Path | Role |
|---|---|
| `tools/install.sh` | Orchestrator: list, pick tools and a mode, or install the full stack (interactive by default) |
| `tools/install_<name>.sh` | One installer per tool (safe to re-run; `--update` and `--reinstall` do the other two modes) |
| `tools/install_pydev.sh` | Separate flow: pyenv via pyenv.run, then a default Python (`PYDEV_PYTHON`) |
| `tools/lib.sh` | Shared helpers and `INSTALL_ORDER` (dependency order) |
| `tools/detect.sh` | `tool_present`, `tool_version` and `manifest_write` (the `setup-env.manifest` file; see [Re-running](#re-running-the-change-log-and-the-tool-manifest)) |

Nothing install-related lives in `bin/`. After `env.sh` loads, `env-install` and
`pydev-install` in `lib/init-install.bash` forward to `install.sh` and `install_pydev.sh`. In
scripts, call `"$BU/tools/install.sh"` directly.

### The menu

`tools/install.sh` with no arguments, and step 10 of `setup-env.sh`, show the
same menu: every tool with its state on this machine, then

| Answer | What it does |
|---|---|
| `m` | install the missing tools only |
| `u` | update the installed tools (leaves the missing ones alone) |
| `a` | reinstall every tool — asks once more, in red, before anything moves |
| `0` | nothing (`none` and Enter are the same) |
| `3 pyenv gh` | install just those, by number or name |

A number or a name always means **install**, so picking a tool that is already
there does nothing: that is what `u` and `a` are for. The four letters are whole
answers and cannot be mixed with a list — `u 3` is an error, not a guess.
`missing`, `installed` and `all` are accepted as the long spellings of `m`, `u`
and `a`.

### Modes

| Mode | A tool that is missing | A tool that is installed |
|---|---|---|
| `install` (default) | installs it | leaves it alone |
| `update` | installs it | moves it to a newer version |
| `reinstall` | installs it | rebuilds it from scratch |

A tool with no path for the mode it was given is **skipped**, not failed: it
prints the commands to do it by hand, and the run still succeeds. The skipped
tools are listed again at the end. `python` is the one with no update path —
pyenv keeps versions side by side, so moving to a newer Python is a choice, not
a maintenance step.

### `tools/install.sh`

Run `tools/install.sh -h` for the full header. Summary:

| Flag | Action |
|---|---|
| *(no args)* | The menu above (needs a terminal) |
| `--list` | Table only (tool, platform, present with version / missing) |
| `--all` | Every tool in `INSTALL_ORDER` |
| `--missing` | Only the tools that are not installed (what `m` picks) |
| `--installed` | Only the tools that are installed (what `u` picks) |
| `--tool NAME` | One or more tools (repeat the flag; runs in dependency order, not argv order) |
| `--mode MODE` | `install` (default), `update` or `reinstall` |
| `--allow-destructive` | Let a reinstall move `~/.pyenv`, `~/.nvm` or `~/.oh-my-zsh` aside and reinstall Homebrew itself; see below |
| `--dry-run` | Show what each `install_<name>.sh` would do |
| `-y`, `--yes` | Skip confirmation (used by `setup-env.sh` after its own prompt) |

Shell shortcut `env-install` maps bare words: `all` → `--all`, `missing` →
`--missing`, `installed` → `--installed`, `update` → `--installed --mode
update`, `reinstall` → `--all --mode reinstall`, and any other word → `--tool
<word>`. Real options pass through unchanged.

```bash
tools/install.sh                           # the menu
tools/install.sh --list
tools/install.sh --dry-run --all
tools/install.sh --tool oh_my_zsh --tool gh
tools/install.sh --installed --mode update          # what u does
tools/install.sh --all --mode reinstall --dry-run   # review what a would do
env-install                                # same as plain install.sh
env-install all
env-install update
env-install --list
env-install gh pyenv python
```

Real installs ask for confirmation unless you pass `-y` or use `--dry-run`.

### Reinstalling, and what it costs

Ten of the fifteen tools are brew formulae or casks: reinstalling them costs a
download and nothing else. The other five hold state that a rebuild throws away,
so each one needs `--allow-destructive` on top of `--mode reinstall`. The menu
asks for it in red and adds the flag itself when you type `yes`; a script has to
pass it, so a `-y` run can never stumble into one of these. Without it they are
skipped and print the manual commands.

| Tool | What a reinstall does | Saved first | Put back |
|---|---|---|---|
| `oh_my_zsh` | moves `~/.oh-my-zsh` aside, clones it again | the whole old tree | `custom/` is copied back automatically |
| `pyenv` | moves `~/.pyenv` aside, installs pyenv again | the old tree, and the version list to `~/.setup-env.pyenv-versions.bak-<stamp>` | run `tools/install_python.sh` to rebuild the Pythons |
| `python` | removes and rebuilds the versions it manages | `pip freeze` per version to `~/.setup-env.pip-freeze-<version>.bak-<stamp>` | packages are listed, not reinstalled (`pip install -r <file>`) |
| `nvm` | moves `~/.nvm` aside, installs nvm again | the old tree | Node versions and the default alias are reinstalled; global npm packages are listed |
| `homebrew` | uninstalls and reinstalls Homebrew (asks for your password) | `brew bundle dump` to `~/.setup-env.Brewfile.bak-<stamp>` | `brew bundle install --file=<that file>`, when you are ready |

Nothing is ever deleted. Each tree is **moved** to `<path>.bak-<timestamp>` and
left there, so the original is intact even if the rebuild fails — every step
prints the one-line command to put it back. Removing those backups when you no
longer want them is your call; nothing in this repo does it for you.

Re-running a reinstall after a failure is safe: the tool is missing by then, so
it is simply installed, and the first backup — the one holding the only original
— is never overwritten.

### `pydev-install`

`pydev-install` (function → `tools/install_pydev.sh`) is for a one-shot pyenv
setup with curl-to-bash confirmation. Prefer `env-install --tool pyenv --tool
python` when you want the same stack as the rest of the tools.

### Tool names (`INSTALL_ORDER`)

| Tool | macOS | Linux |
|---|---|---|
| `homebrew` | installs Homebrew | skipped |
| `git` | Homebrew's git, never the Xcode stub at `/usr/bin/git` | package manager (root) |
| `sqlite3` | preinstalled | package manager (root) |
| `oh_my_zsh` | zsh if needed, then Oh My Zsh into `~/.oh-my-zsh` | same (does not edit `.zshrc` or change login shell) |
| `pyenv`, `python`, `pip`, `nvm` | home directory (`~/.pyenv`, `~/.nvm`); build libraries via brew | same; build libraries via the package manager if root is available, else a warning |
|  |  | (`pyenv`, `python` and `nvm` need `--allow-destructive` to reinstall; see above) |
| `vim` | brew | package manager (root) |
| `gh` | brew | official release tarball in `~/.local/share/gh`, linked from `~/.local/bin` (no root) |
| `shellcheck` | brew | package manager (root); `ShellCheck` on Fedora/EPEL. The linter the [CI](#ci) gate runs |
| `claude` | brew cask | Anthropic's installer script, under `~/.local` |
| `gu` | Homebrew formula `amit-varde/tap/gu`, plus the Claude Code plugin `gu@good-utils` | the same with brew; without it the package's installer, under `~/.local`, plus the plugin |
| `graphify` | `uv tool install graphifyy` (or `pipx`), then `graphify install` for the Claude Code `/graphify` skill | the same |
| `caveman` | `npx @caveman-ai/cli@latest` (Node 22.13+; interactive) | the same |
| `macvim`, `docker`, `iterm2`, `cursor`, `vscode` | brew casks | skipped; it prints where to get it |

#### gu

`tools/install_gu.sh` installs [good-utils](https://github.com/amit-varde/good-utils):
the `gu` command and the shell tools, and the Claude Code plugin with the `/gu-*`
skills. `setup-env.sh`'s `gu` step runs the same installer. What it installs from
(formula, installer, marketplace, plugin, old marketplace name) is in [`config/gu.yaml`](../config/gu.yaml).

- **Present means both halves.** `env-toolcheck.sh` and the menu count `gu` as
  installed only when the package and, where `claude` exists, the plugin are
  there. A lone `env-scan` on `PATH` does not count.
- **A copy from the package's installer stays with it**, even on a machine that
  has brew, so two copies never shadow each other.
- **Failure and recovery.** The two halves are independent. A run that fails or
  is killed part way is run again and installs only what is missing. Without
  `claude` the plugin is skipped with a message: install claude, then
  `env-install gu`.
- **The marketplace was renamed from `gu` to `good-utils`,** so `gu@gu` is now
  `gu@good-utils`. Claude Code cannot rename a marketplace it has added, so
  `env-install gu` (any mode) moves a machine that still has `gu` from
  `amit-varde/good-utils`: it copies your
  `plugins/data/gu-gu/wtf.yaml` (under `$CLAUDE_CONFIG_DIR`, else `~/.claude`)
  to `gu-good-utils/` without overwriting, uninstalls `gu@gu`, removes `gu`,
  adds the marketplace again and installs `gu@good-utils`. Restart Claude Code
  sessions afterwards. `--dry-run` prints the steps and changes nothing.
  - A marketplace `gu` from any other source is left alone.
  - A `gu` added from your own good-utils checkout is not replaced: the run
    stops and names that checkout's `setup.sh`, which moves it.
  - A run that stops part way is run again. The move needs `python3`.
  - A settings file that names `gu@gu` although `gu` was never added is
    reported, not edited. `setup-env.sh` replaces `~/.claude/settings.json`
    only while it is its unedited copy; it merges nothing.

| Question | Answer |
|---|---|
| Update | `env-install gu --mode update` (both halves) |
| If the install fails | The installer names what failed. Run it again: it installs only what is still missing |
| If `gu` is missing later | `env-doctor` FAILs, the pre-commit hook refuses the commit, and the export scripts stop and name the fix |
| Remove | `brew uninstall gu` (without Homebrew, the package installer's `--uninstall`); `claude plugin uninstall gu@good-utils` |
| State | `gu` keeps repo locks in `<gitdir>/gu-lock/` |

The command reference lives with the code, in the
[good-utils README](https://github.com/amit-varde/good-utils#readme). env adds only
the `wt` and `wt-*` aliases, short spellings of `gu worktree`
([Worktree flow](worktree-flow.md)). Scripts find the tools through
`lib/gu-pkg.bash`: `GU_PKG_DIR` (a good-utils checkout, used by CI and for
testing), then `PATH`, then `bin_dirs` of `config/gu.yaml`.

#### graphify

`tools/install_graphify.sh` installs [graphify](https://github.com/Graphify-Labs/graphify)
(Apache-2.0): the `graphify` command, which turns a codebase into a queryable
knowledge graph, and its `/graphify` skill for Claude Code. Then, in a project,
type `/graphify .` in Claude Code. Where the package comes from is in
[`config/ai-tools.yaml`](../config/ai-tools.yaml).

- **Two halves.** The package (`uv tool install graphifyy`; the PyPI name has two
  y's) and the skill (`graphify install`, written into the Claude config dir).
  uv is used when it is on `PATH`, else pipx. pipx runs on the `python3` on
  `PATH`, which must be 3.11.5 or newer; uv fetches a Python that fits. With
  neither, the installer stops and prints how to get one.
- **No `claude`:** the package installs and the skill step is skipped with a
  message. Install claude, then `env-install graphify --mode update`.
- **Modes.** `install` leaves an installed graphify alone, except that it
  registers the skill when the package is there and the skill is not. `update`
  runs `uv tool upgrade` (or `pipx upgrade`) and `graphify install` again.
  `reinstall` rebuilds the tool environment (`uv tool install --reinstall`,
  `pipx reinstall`) and registers the skill again. Neither needs
  `--allow-destructive`: nothing of yours lives in the tool environment, and the
  `graphify-out/` folders in your projects are not touched.
- **Failure and recovery.** A run that fails or is killed between the two halves
  is run again: it sees the command and no skill, and runs only `graphify
  install`. A package that installed but is not on `PATH` is reported with the
  fix (`uv tool update-shell` or `pipx ensurepath`, then a new shell).
- **Present** means `graphify` is on `PATH`.

| Question | Answer |
|---|---|
| Update | `env-install graphify --mode update` |
| Remove | `graphify uninstall`, then `uv tool uninstall graphifyy` (or `pipx uninstall graphifyy`) |
| State | uv's or pipx's tool environment, and the skill under `~/.claude/skills/graphify/` |
| Privacy | Code is parsed locally. Docs, PDFs and images use your assistant's model for a semantic pass; see the [upstream README](https://github.com/Graphify-Labs/graphify#readme) |

#### caveman

`tools/install_caveman.sh` runs the installer of
[caveman](https://github.com/JuliusBrussee/caveman) (Apache-2.0): `npx
@caveman-ai/cli@latest`. Caveman makes coding agents answer shorter and read
less, and wires itself into every agent it finds. Settings are in
[`config/ai-tools.yaml`](../config/ai-tools.yaml).

- **Needs Node 22.13 or newer** (`env-install nvm`, then `nvm install 22`; the
  installer loads nvm itself when `node` is not on `PATH`) **and a terminal.**
  Upstream's installer lists the agents it found and the files it will change,
  and waits for Enter. With no terminal the installer prints the command and
  exits 3 (skipped, not failed), so a `-y` run never hangs on it.
- **It edits agent settings.** For Claude Code that is hooks and a status line in
  `~/.claude/settings.json`. `setup-env.sh` replaces that file only while it is
  its own unedited copy, so run caveman's installer after setup, not before, or
  expect setup to ask. Caveman's optional "Auto" routing talks to Caveman Cloud
  only after `caveman login`; `caveman off routing` stops it.
- **Modes.** `install` leaves an installed caveman alone. `update` and
  `reinstall` run the same `@latest` command again: upstream says an older copy
  on the machine wins unless `@latest` is named.
- **Failure and recovery.** A run that fails or is killed part way is run again;
  upstream's installer is safe to re-run. `caveman doctor` lists one problem per
  line with its fix.
- **Present** means `caveman` is on `PATH`. Whether upstream's installer puts the
  command on `PATH` by itself was not verified here: if `env-install --list` still
  says missing after a successful run, `npm install -g @caveman-ai/cli`.

| Question | Answer |
|---|---|
| Update | `env-install caveman --mode update` |
| What is on | `caveman status` |
| Remove | Upstream's uninstall; see its [README](https://github.com/JuliusBrussee/caveman#readme) |
| State | Each agent's config dir, and `~/.config/caveman/` |

#### `git` on macOS

`/usr/bin/git` on macOS is a stub from the Xcode Command Line Tools. It exists
on a machine with no git, and after an Xcode update it refuses to run
(an `xcrun` error or a licence message) until the tools are reinstalled or
the licence is accepted. A script that calls `git` then fails halfway.
`tools/install_git.sh` installs Homebrew's git
instead, so git no longer depends on Xcode:

```bash
./tools/install_git.sh              # install when Homebrew's git is missing
./tools/install_git.sh --update     # brew upgrade git
./tools/install_git.sh --reinstall  # brew reinstall git
./tools/install_git.sh --dry-run    # print the commands, change nothing
```

- **Detection looks at Homebrew's copy, not `command -v git`.** `tool_present git`,
  `tool_version git`, `env-toolcheck.sh` and the manifest use
  `$(brew --prefix)/bin/git` on macOS, because `command -v git` finds the stub
  whether or not a working git exists. On Linux they use `command -v git`.
- **Idempotent.** With Homebrew's git present, a second run prints
  `already installed: git (<path>)` and changes nothing.
- **PATH order.** `command -v git` is Homebrew's git only when its bin
  directory comes before `/usr/bin`. The script never edits a shell startup
  file; it warns when the order is wrong. `eval "$(brew shellenv)"` (which
  `init-paths` runs) fixes it.
- **Failure and recovery.** Homebrew missing: nothing is changed; run
  `tools/install_homebrew.sh`. A `brew` failure leaves Homebrew's own state
  only (this script keeps none), so re-running it is the recovery; `brew
  doctor` explains a stuck lock. The Xcode stub is never touched.
- **Known gap.** The `prereqs` step of `setup-env.sh` and `bootstrap.sh` still
  tests `have git`, which accepts the stub. Run `tools/install_git.sh` on a Mac
  whose git fails.

Without root, a package that needs the package manager is not installed: the
installer prints the exact command to give an admin and moves on. Add a tool by
dropping in `tools/install_<name>.sh` and appending its name to `INSTALL_ORDER`
in `tools/lib.sh`.

`tools/install_aihero_scripts.sh` is not a tool installer. It installs five
AI Hero skills (`improve-codebase-architecture`, `diagnosing-bugs`, `triage`,
`wizard`, `implement-spec`) from `mattpocock/skills` into a git repo, as
project files under `.agents/skills/` and `skills-lock.json`. It needs Node.js
22.20 or newer, because that is what `npx skills` requires. It is not in
`INSTALL_ORDER`.

```bash
./tools/install_aihero_scripts.sh ~/work/some-repo
./tools/install_aihero_scripts.sh ~/work/some-repo --update
./tools/install_aihero_scripts.sh ~/work/some-repo --reinstall
./tools/install_aihero_scripts.sh ~/work/some-repo --uninstall
./tools/install_aihero_scripts.sh --list
```

Install leaves a skill that is already from this source. Update refreshes
those and installs any of the five that are missing. Reinstall removes them
and adds them again. Uninstall removes only these five. A skill of the same
name from somewhere else is left in place, and a reinstall stops before it
removes anything. `--dry-run` prints the `npx` command and writes nothing.

## Desktop shortcuts

`create-work-shortcuts` (alias `wsc`) writes `<Desktop>/<name>.code-workspace` for each
directory directly under `$WORK`. Double-click one to open that directory in your
editor. The files hold absolute paths for this machine, so they are generated
locally and never committed.

```bash
create-work-shortcuts --list       # what exists, what would change
create-work-shortcuts              # create or refresh
create-work-shortcuts --exclude scratch --exclude archive
create-work-shortcuts --adopt      # also take over hand-made files of the same name
create-work-shortcuts --prune      # drop shortcuts whose directory is gone
```

- Each generated file starts with `// generated by create-work-shortcuts` (the
  old `// generated by work-shortcuts` line is still recognized). Only those
  files are updated or pruned; a hand-made file is reported and left alone
  unless you pass `--adopt`.
- Replaced and pruned files are moved to `Desktop/.work-shortcuts-bak/`, not
  deleted.
- On Linux the Desktop is `xdg-user-dir DESKTOP` (else `~/Desktop`). With no
  Desktop folder (a headless host), it does nothing.
- Shortcuts open in your default app for `.code-workspace` files. Opening them
  from the Dock or Finder does not go through `cursor-ide`; see
  [Cursor](cursor.md) for what that means for IDE mode.

## Releasing

1. Add the entry to `CHANGELOG.md` in a pull request. Nothing writes it for you;
   a change that breaks a machine or a consumer goes under **Breaking**.
2. Once it is on `main`, run `/gu-gh-release` in Claude Code. It suggests the
   version, drafts the notes from what merged, then tags and publishes.

The tag is what another repo pins as a git submodule; `gu pins` audits that pin.
