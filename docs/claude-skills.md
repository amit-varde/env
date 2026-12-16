# Claude Code skills (`claude/skills/`)

[← README](../README.md)

`~/.claude/skills` links here, so each folder is a `/command` in Claude Code. Cursor
also reads `~/.claude/skills`, so the same skills show up there. Every skill is
interactive: it asks before changing anything.

The git and GitHub skills, `/gu:<name>`, are **not in this repo**. They are the `gu`
plugin from [good-utils](https://github.com/amit-varde/good-utils), installed by
`./setup-env.sh --only gu` (see [gu](gu.md)). A plugin is not under
`~/.claude/skills`, so Cursor does not see them; in Cursor, run the `gu` command.

Shared **user** settings (permissions, sandbox, [Code Mode](claude-code.md) default)
live in `claude/settings.json`, not in individual skills. That file also enables the
`gu@gu` plugin.

`setup-env.sh` links every folder that contains a `SKILL.md`, and `env-doctor`
checks that each one has `name` and `description` front matter. It also links
**helper kits**: folders without a `SKILL.md` that skills run by path, marked by a
`CONVENTIONS.md` or a `bin/` folder. The repo ships none today. A link left behind
by a skill that was removed from the repo is deleted by the `claude` step.
`claude/skills/synced/` is managed by your Claude account, not by this repo, so it
is left alone.

| Skill | Use it to | Example |
|---|---|---|
| `/env-ssh` | Check `~/.ssh` permissions, link config and keys, set user/key, clean old backups, verify hosts ([details](ssh.md)) | `/env-ssh status`<br>`/env-ssh test myhost` |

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

To add one: create `claude/skills/<name>/SKILL.md` with `name` and
`description` front matter. It appears as `/<name>` in new sessions.
