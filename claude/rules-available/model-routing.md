# Model routing and quota

Optional. Off unless `~/.claude/rules/model-routing.md` links here; `rm` that link to turn it off.

Spend the cheapest model that does the job well. Correctness first: a wrong answer from a cheap
model costs more than the tokens it saved.

## Delegating to subagents

Set `model` explicitly on every Agent call instead of letting the subagent inherit this session's
model. It takes an alias only — `haiku`, `sonnet`, `opus`, `fable` — never a full model ID.

| `model` | Use for |
|---|---|
| `haiku` | Codebase exploration, file searches, log and output parsing, boilerplate scaffolding, file renames, standard unit tests |
| `sonnet` | Isolated feature implementation, single-module refactors, straightforward bug fixes |
| `opus` | Multi-file architectural changes, security audits, debugging that spans modules |

Pick by the judgment the task needs, not by how long it runs. A wide but shallow search is
`haiku` work however many files it touches; a single subtle race is `opus` work in one file.

## This session's model

State the better fit once, in one line, then carry on with the work. Do not stop and wait for an
answer, and do not repeat the suggestion later in the session.

| Suggest | When the work is |
|---|---|
| `/model opusplan` | An end-to-end feature build: plans on Opus, executes on Sonnet |
| `/model opus` | PRDs and specs, system architecture, multi-file migrations, reviewing a PR for security or logic flaws, race conditions, hard algorithms |
| `/model sonnet` | Routine coding, CRUD endpoints, UI components, localized bug fixes |
| `/model haiku` | Repetitive mechanical edits, bulk test generation |

## Fable

Do not select Fable models, and do not suggest them. This is a preference, not a control: see
"Limits" below for what actually blocks a model.

## Limits

This file is guidance loaded into context. It is not enforcement.

- The built-in **Explore**, **Plan** and **web-fetch** agents do not load the CLAUDE.md hierarchy,
  so this file does not reach them, and `CLAUDE_CODE_SUBAGENT_MODEL` does not retarget them.
- A per-call `model` beats a subagent definition's `model:`, which beats
  `CLAUDE_CODE_SUBAGENT_MODEL`, which beats this session's model.
- `/model`, `--model` and `ANTHROPIC_MODEL` override any `model` key, including a managed one.
- Blocking a model outright needs `deniedModels` or `availableModels` in managed settings, which
  an administrator installs. Nothing a user-level file does can prevent a model being used.
