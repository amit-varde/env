# Claude model routing and quota

[← README](../README.md)

Spending the cheapest model that does a job well is worth real money on a capped plan, but it is
also a preference: nobody should inherit it by installing this repo. So everything on this page is
**off by default**, in three switches you turn on one at a time.

| Switch | What it changes | Where it lives | Default |
|---|---|---|---|
| The routing rule | Guidance Claude reads every session: which model to delegate at, which `/model` to suggest | `claude/rules-available/model-routing.md`, linked into `~/.claude/rules/` | off |
| Subagent default model | What a subagent actually costs when nothing names a model | `env.CLAUDE_CODE_SUBAGENT_MODEL` in your own `settings.local.json` | off |
| Fable deny | Refuses an Agent call whose `model` argument is literally `fable` | `permissions.deny` in your own `settings.local.json` | off |

The first is advice. The second is the one that changes cost on its own. The third is a narrow
guard, not a block — see [What none of this can do](#what-none-of-this-can-do).

## The routing rule

[`claude/rules-available/model-routing.md`](../claude/rules-available/model-routing.md) says, in
short: delegate exploration, searching, log parsing and boilerplate at `haiku`; isolated features,
single-module refactors and straightforward fixes at `sonnet`; architecture, security audits and
cross-module debugging at `opus`. It also lists the `/model` worth suggesting for a session, and
asks for that suggestion to be stated once and not blocked on.

Claude Code auto-loads **every `.md` under `~/.claude/rules/`**, always-on, at the same priority
as `CLAUDE.md`. That is why the rule ships under `rules-available/` instead: `rules-available` is
a name Claude Code knows nothing about, so the file sits inert until you link it. It matters here
because `~/.claude` is normally a symlink to this repo's `claude/` folder — a rule committed under
`claude/rules/` would be live for everyone who pulls.

### Turn it on

```bash
./setup-env.sh --only claude
```

It asks, and defaults to **no**. A run that cannot ask — `-y`, or no terminal — leaves it off.

By hand, from the repo root, in either `~/.claude` layout:

```bash
mkdir -p ~/.claude/rules && ln -s "$PWD/claude/rules-available/model-routing.md" ~/.claude/rules/model-routing.md
```

Link the **main checkout**, never a worktree: a link into a worktree dies with it, and
`env-doctor` fails any it finds.

### Turn it off

```bash
rm ~/.claude/rules/model-routing.md
```

Deleting the link is the documented way to retire a user-level rule; there is no frontmatter flag
and no settings key that disables one. To keep the link but exclude it on one machine, use
`claudeMdExcludes` in `settings.local.json`.

`claude/rules/` is git-ignored on purpose, so the link you create inside the repo tree (the normal
layout) never shows up in `git status` and never reaches a commit.

## Subagent default model

The rule asks Claude to pass `model` on each Agent call. This sets the floor for when it doesn't —
subagents, agent-team teammates and workflow agents that no one assigned a model:

```json
{
  "env": {
    "CLAUDE_CODE_SUBAGENT_MODEL": "haiku"
  }
}
```

Put that in your own `claude/settings.local.json` (git-ignored, per machine). If you already copied
`claude/settings.local.json.example` to turn Code Mode off, add the key to **that file's existing
`env` block** rather than starting a second file — the last layer to define a key wins, not the
last file you wrote.

Values are an alias (`haiku`, `sonnet`, `opus`) or a full model ID. `inherit` is the same as unset.
Adding `"CLAUDE_CODE_SUBAGENT_MODEL_FORCE": "1"` (needs `claude` ≥ 2.1.257) applies it to every
subagent and ignores per-call and per-definition models — a blunt instrument, and it will send
`opus` work to `haiku` too.

This is a **default, not a cap**: anything that names a model beats it.

## Fable

The rule states a preference not to select or suggest Fable models. To make a literal Agent call
with `model: fable` fail as well:

```json
{
  "permissions": {
    "deny": ["Agent(model:fable)"]
  }
}
```

Read that narrowly. It matches the **literal `model` argument** of an Agent call. It does not match
a full model ID, a subagent definition's `model:` field, `/model fable`, or `--model fable`.

Note that [Claude Code](claude-code.md) lists Fable 5.2 among the models Code Mode supports. That
is upstream fact; this page is a preference. They do not contradict each other — nothing here
makes Fable unavailable.

## Precedence

For a subagent's model, first match wins:

1. The `model` argument on the Agent call (aliases only — no full IDs, no `inherit`).
2. The `model:` field in the subagent's own definition, `inherit` included.
3. `CLAUDE_CODE_SUBAGENT_MODEL`.
4. The session's model (or the spawning subagent's, for a nested one).

For the session's model: `/model` during the session, then `--model`, then `ANTHROPIC_MODEL`, then
a `model` key in any settings file, then `ANTHROPIC_DEFAULT_MODEL`.

Aliases currently resolve to Opus 5.5, Sonnet 5.5, Haiku 5.5 and Fable 5.2 on the Anthropic API.
Other providers differ — on Bedrock, `sonnet` is Sonnet 4.5. `opusplan` plans on Opus and executes
on Sonnet.

## What `env-doctor` reports

In the **Claude Code settings and skills** section:

```text
  ok    model routing rule on (~/.claude/rules/model-routing.md -> the repo's)
  ok    subagent default model: haiku (CLAUDE_CODE_SUBAGENT_MODEL via settings.local.json)
```

With both switches off, it still reports `ok` — off is the default, not a problem, so
`env-doctor -q` ("problems only") stays silent about it:

```text
  ok    model routing rule off (optional, the default). Turn it on: ./setup-env.sh --only claude
  ok    no subagent default model (optional; subagents inherit the session model). Set env.CLAUDE_CODE_SUBAGENT_MODEL in settings.local.json
```

It warns only when something is actually broken: a link that dangles, one that points somewhere
other than the repo's rule, or a real file where the link belongs (which silently stops following
the repo).

## What none of this can do

Worth knowing before you rely on any of it:

- The built-in **Explore**, **Plan** and **web-fetch** agents do not load the `CLAUDE.md`
  hierarchy, so the rule never reaches them, and `CLAUDE_CODE_SUBAGENT_MODEL` does not retarget
  them. A subagent defined with `omitClaudeMd: true` misses it too.
- A rules file is context, not a control. Claude can read it and still choose otherwise.
- **Blocking a model needs managed settings.** `deniedModels` and `availableModelsMatch: "exact"`
  are managed-only, and `availableModels` is enforced only when managed — that is
  `/Library/Application Support/ClaudeCode/managed-settings.json` on macOS or
  `/etc/claude-code/managed-settings.json` on Linux, installed by whoever administers the machine.
  Nothing a user-level repo ships can prevent a model being used.
- `--model` and `ANTHROPIC_MODEL` beat a `model` key even in managed settings. Only the allowlist
  and denylist actually pin a choice.

## Related

- [Claude Code](claude-code.md) — shared `settings.json`, Code Mode, permissions, sandbox
- [Claude Code skills](claude-skills.md) — the `/gu:<name>` and machine setup skills
- [Customize](customize.md) — which file to edit to make this repo yours
- [Anthropic: user-level rules](https://code.claude.com/docs/en/memory) — how `~/.claude/rules/` loads
- [Anthropic: subagents](https://code.claude.com/docs/en/sub-agents) — model precedence and frontmatter
