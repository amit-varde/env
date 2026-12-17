# Claude Code skills

[← README](../README.md)

Skills come from two places.

**env's own**, in `claude/skills/`. `~/.claude/skills` links here, so each folder
is a `/command` in Claude Code. Cursor also reads `~/.claude/skills`, so the same
skills show up there.

| Skill | Use it to | Example |
|---|---|---|
| `/env-ssh` | Check `~/.ssh` permissions, link config and keys, set user/key, clean old backups, verify hosts ([details](ssh.md)) | `/env-ssh status`<br>`/env-ssh test myhost` |

**The gu plugin**, from [good-utils](https://github.com/amit-varde/good-utils):
`/gu:status`, `/gu:push`, `/gu:pr-create`, `/gu:merge`, `/gu:worktree`,
`/gu:release` and the rest, for git and GitHub work on one repo or every repo
under `$WORK`. `env-install gu` installs it, and `claude/settings.json` names its
marketplace so a machine that only copies the settings still knows it. The list
and the examples live with the skills, in good-utils: there is no second copy
here to go stale. Typing `/gu:` in Claude Code lists them.

Every skill is interactive: it asks before changing anything.

Shared **user** settings (permissions, sandbox, [Code Mode](claude-code.md) default)
live in `claude/settings.json`, not in individual skills.

`setup-env.sh` links every folder of `claude/skills/` that contains a `SKILL.md`,
and `env-doctor` checks that each one has `name` and `description` front matter.
It also removes the links to env's old `gu-*` skills, which would dangle.
`claude/skills/synced/` is managed by your Claude account, not by this repo, so
it is left alone.

To add one here: create `claude/skills/<name>/SKILL.md` with `name` and
`description` front matter. It appears as `/<name>` in new sessions. A git or
GitHub skill belongs in good-utils instead.
