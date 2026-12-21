# Claude Code skills

[← README](../README.md)

Setup copies each folder into `~/.claude/skills`, where it is a `/command` in Claude
Code. Cursor also reads `~/.claude/skills`, so the same skills show up there. Every skill is
interactive: it asks before changing anything.

The git and GitHub skills, `/gu:<name>`, are **not in this repo**. They are the `gu`
plugin from [good-utils](https://github.com/amit-varde/good-utils), installed by
`./setup-env.sh --only gu` (see [gu](setup.md#gu)). A plugin is not under
`~/.claude/skills`, so Cursor does not see them; in Cursor, run the `gu` command.

Shared **user** settings (permissions, sandbox, [Code Mode](claude-code.md) default)
live in `skel/claude/settings.json`, not in individual skills. That file also enables the
`gu@gu` plugin.


| Skill | Use it to | Example |
|---|---|---|
| `/env-ssh` | Check `~/.ssh` permissions, link config and keys, set user/key, clean old backups, verify hosts ([details](ssh.md)) | `/env-ssh status`<br>`/env-ssh test myhost` |
| `/karpathy-guidelines` | Apply Karpathy-inspired coding guidelines: think before coding, simplicity, surgical changes, verifiable goals. Source: [andrej-karpathy-skills](https://github.com/multica-ai/andrej-karpathy-skills) (MIT). The same rules are in `skel/claude/CLAUDE.md.example`, and `.cursor/rules/karpathy-guidelines.mdc` applies them to Cursor in this repo | `/karpathy-guidelines` |

The `gu` plugin's skills, grouped by the job they do:

| Job | Skills |
|---|---|
| Repo health across `$WORK` | `/gu:status`, `/gu:update`, `/gu:lock`, `/gu:unlock` and their `-all` forms |
| Branches and worktrees ([Worktree flow](worktree-flow.md)) | `/gu:worktree`, `/gu:br` and their `-all` forms, `/gu:repo`, `/gu:fork-sync` ([Forks](fork.md)) |
| Changes and pull requests | `/gu:push`, `/gu:pr-create`, `/gu:pr-status`, `/gu:pr-feedback`, `/gu:pr-review`, `/gu:merge` |
| GitHub project work | `/gu:issues`, `/gu:actions`, `/gu:release` |
| Access | `/gu:auth` |

The plugin's own list is in
[good-utils](https://github.com/amit-varde/good-utils/tree/main/plugins/gu/skills).

`setup-env.sh` copies every folder of `skel/claude/skills/` that contains a
`SKILL.md`, and every **helper kit**: a folder without one that skills run by
path, marked by a `CONVENTIONS.md` or a `bin/` folder (the repo ships none
today). `env-doctor` checks that each skill has `name` and `description` front
matter and that the copies are not older than the repo's. Re-run
`./setup-env.sh --only claude` after changing a skill. A file that leaves the
repo leaves `~/.claude` too, unless you edited it, and dead links to skills the
repo no longer has are removed. `skel/claude/skills/synced/` is managed by your
Claude account, not by this repo, so it is left alone.

To add one here: create `skel/claude/skills/<name>/SKILL.md` with `name` and
`description` front matter. It appears as `/<name>` in new sessions. A git or
GitHub skill belongs in good-utils instead.
