# gu and its aliases

[← README](../README.md)

`gu` (git utils, named like `bu` for bash utils and `fu` for file utils) is a command
and a set of Claude Code skills, `/gu:<name>`. It is **not part of this repo**. It is
published in [good-utils](https://github.com/amit-varde/good-utils), and env installs the released package, so this repo
has one copy of nothing: no `bin/gu`, no `bin/env-scan`, no `gu-*` skills.

The command reference lives with the code:

| Read | For |
|---|---|
| [good-utils README](https://github.com/amit-varde/good-utils#readme) | Installing without env |
| [gu commands](https://github.com/amit-varde/good-utils/blob/main/plugins/gu/libexec/README.md) | Every command and option (`gu help` prints the same list) |
| [gu conventions](https://github.com/amit-varde/good-utils/blob/main/plugins/gu/libexec/CONVENTIONS.md) | Scope (`<repo>`, `--all-repos`), options and the safety rules every skill follows |
| [Migrating from env](https://github.com/amit-varde/good-utils/blob/main/docs/migrating-from-env.md) | What changed for anyone who used env's `gu-*` skills |

## Installation

`./setup-env.sh --only gu` installs what is missing:

| What | How | Gives |
|---|---|---|
| Command-line tools | `brew install amit-varde/tap/gu`, or the release installer when there is no Homebrew | `gu`, `env-scan`, `env-scan-commits`, `env-check`, `env-check-path`, `fname`, `fu-open`, `fu-split-file`, `fu-dos2unix`, `run-cmd`, `run-make`, `run-py`, `pydev`, `pypi-setup-project`, `pypi-validate-project` |
| Claude Code plugin | `claude plugin marketplace add amit-varde/good-utils`, then `claude plugin install gu@gu` | The `/gu:<name>` skills. Skipped when the `claude` command is missing |

The names (formula, installer, marketplace, plugin) and the folders searched when
`PATH` is short are in [`gu.yaml`](../gu.yaml).

| Question | Answer |
|---|---|
| Update | `brew upgrade gu`; `claude plugin update gu@gu` |
| If the install fails | The step names what failed and changes nothing else. Run it again: it installs only what is still missing |
| If `gu` is missing later | `env-doctor` FAILs, the pre-commit hook refuses the commit, `gu-push`, `gu-update` and `create_release.sh` stop and name the fix |
| Remove | `brew uninstall gu`; `claude plugin uninstall gu@gu` |
| State | `gu` keeps repo locks in `<gitdir>/gu-lock/`, unchanged from env's version |

env's own scripts find the tools through `lib/gu-pkg.bash`: `GU_PKG_DIR` (a
good-utils checkout, used by CI and for testing), then `PATH`, then `bin_dirs` of
`gu.yaml`.

## Aliases

env adds shorter names on top of `gu`. They are defined in [`alias`](../alias), and
good-utils does not ship them.

```text
gu <command> [args]          the command itself
gu-<command> [args]          one command, e.g. gu-ws, gu-ctx, gu-pr 12
gu-<skill> [args]            what the /gu:<skill> skill looks at first, e.g. gu-status, gu-merge
gu-<skill>-all [args]        the same, over every repo under $WORK, e.g. gu-status-all
wt <subcommand> / wt-*       worktrees (see Worktree flow)
```

`bin/gu-update` and `bin/gu-push` are env's own commands: non-interactive wrappers
that run `gu update` and `gu push` with the plan shown first, over one repo or all
of them.

## Aliases by skill

Each `/gu:<skill>` skill in Claude Code has a shell alias of the same name, where
one command is what that skill looks at first. Run it to see what the skill would
start from.

| Skill | Shell alias | Runs |
|---|---|---|
| `/gu:status` | `gu-status` | `gu ws` (this repo) |
| `/gu:status-all` | `gu-status-all` | `gu ws --all-repos` |
| `/gu:update`, `/gu:update-all` | `gu-update`, `gu-update-all` | the `gu-update` command (not an alias of `gu`) |
| `/gu:push` | `gu-push` | the `gu-push` command (not an alias of `gu`) |
| `/gu:pr-status` | `gu-pr-status` | `gu prs --here` |
| `/gu:pr-status-all` | `gu-pr-status-all` | `gu prs --mine` |
| `/gu:pr-review` | `gu-pr-review` | `gu prs --review` |
| `/gu:merge` | `gu-merge` | `gu prs --here` |
| `/gu:actions` | `gu-actions` | `gu ci` |
| `/gu:br` | `gu-br` | `gu br` (= `gu br --list`) |
| `/gu:repo` | `gu-repo` | `gu ctx` |
| `/gu:lock`, `/gu:unlock` | `gu-lock`, `gu-unlock` | `gu lock`, `gu unlock` |
| `/gu:lock-all`, `/gu:unlock-all` | `gu-lock-all`, `gu-unlock-all` | the same, `--all-repos` |
| `/gu:release` | `gu-release` | `gu release` |
| `/gu:auth` | `gu-auth` | `gu auth` |
| `/gu:worktree` | `gu-worktree` (or `wt`) | `gu worktree` |
| `/gu:worktree-all` | `gu-worktree-all` | `gu worktree --list --all-repos --fetch --gh` |
| `/gu:fork-sync` | `gu-fork-sync` | `gu fork --status` |

`/gu:pr-create`, `/gu:pr-feedback` and `/gu:issues` have no alias: they mostly
run `git` and `gh` actions. Their facts come from `gu-ctx`, `gu-pr` and
`gu-threads`. `/gu:push` has `bin/gu-push`, a command of its own like
`gu-update` (one confirmation, or none with `-f`), rather than an alias.
Neither `/gu:br-all`, `/gu:push-all` nor `/gu:fork-sync-all` has one:
each loops a single-repo command and decides per repo, which is the skill's job.

## Examples

```bash
gu-status
```

```bash
gu-ctx my-repo-1
```

```bash
gu-pr-status
```

```bash
gu-pr 12
```

```bash
gu-ci 12
```

```bash
gu-lock my-repo-2 --reason "tapeout freeze"
```

```bash
gu-status-all
```

```bash
gu-br --switch main
```

```bash
gu-push -n
```

```bash
gu-push -f -m "fix the login timeout"
```

## Notes

- Aliases load in interactive shells only. From scripts, call `gu <command>`.
- Commands that ask GitHub need `gh` signed in. `gu-auth` explains what is wrong
  when they fail.
