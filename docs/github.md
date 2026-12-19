# GitHub repo settings

[← README](../README.md)

Branch protection as a file in the repo, applied by a script. Governance you can
review, reproduce on a fork, and audit, rather than a page in the GitHub UI that
nobody can diff.

| Path | What it is |
|---|---|
| `config/branchset_rules.yaml` | env's rulesets: what is protected and how |
| `tests/test-ruleset.sh` | What that file must say: checked in CI |
| `tools/gh_ruleset.sh` in the gu package | Applies a rulesets file to a repo |

The script, and the pull request templates with their installer
(`gh_pr_template.sh`), live in [good-utils](https://github.com/amit-varde/good-utils),
which `env-install gu` installs. They are not on `PATH`; this prints the folder
they are in:

```bash
tools="$(dirname "$(dirname "$(realpath "$(command -v env-scan)")")")/tools"
```

## Rulesets

Rulesets replace legacy branch protection. They are layered (one repo can carry
several at once, targeting branches, tags and pushes) and each is applied by
name. Run these from env's checkout; `--conf` points the script at env's file
instead of its own:

```bash
"$tools/gh_ruleset.sh" --conf config/branchset_rules.yaml --list
```

```bash
"$tools/gh_ruleset.sh" --conf config/branchset_rules.yaml --enable-all --dry-run
```

```bash
"$tools/gh_ruleset.sh" --conf config/branchset_rules.yaml --enable default_branch release_tags
```

| Flag | Action |
|---|---|
| `--repo TARGET` | The repo to act on: `owner/name`, a GitHub URL, or a local path. Default: the repo holding `$PWD` |
| `--enable NAME…` | Create or update these rulesets from the config |
| `--enable-all` | Every ruleset in the config |
| `--disable NAME…` | Delete these rulesets from the repo |
| `--disable-all` | Delete every ruleset the config names |
| `--list` | The config's rulesets, and whether each is on the repo |
| `--show NAME` | Print the JSON payload for one ruleset; contacts nobody |
| `--conf FILE` | Config to read (default: the package's own `gh/branchset_rules.yaml`, so always pass env's) |
| `-n`, `--dry-run` | Print the method, endpoint and JSON; change nothing |
| `-y`, `--yes` | Accept every prompt |
| `-h`, `--help` | This, from the script's own header |

Exit codes: `0` done, nothing to do or declined; `1` a ruleset could not be
applied, or the config could not be read; `2` bad usage, or a ruleset name that
is not in the config.

### Only what you name

`--enable` creates or updates the rulesets you name and `--disable` deletes
them. A ruleset on the repo that the config does **not** mention is left
exactly as it is — `--list` reports it, and nothing here deletes it. There is
no mode that reconciles a repo down to the file, because that would remove what
someone added in the UI for a reason the file cannot know.

### What ships

| Ruleset | Target | Enforcement | What it does |
|---|---|---|---|
| `default_branch` | `~DEFAULT_BRANCH` | active | No deletion, no force push, a pull request with all four `ci` jobs green, stale approvals dismissed, conversations resolved. **Zero approvals required** — see below |
| `release_tags` | `refs/tags/v*` | active | A published tag cannot be moved or deleted |
| `naming_conventions` | `refs/heads/**` | **commented out** | Would report (not block) a branch name with no prefix, and a commit subject that is neither a conventional commit nor a merge. Not shipped — see below |
| `repo_hygiene` | push | **commented out** | Would block files over 25 MB, `.exe`/`.dmg`/`.zip`/`.jar`, and direct pushes to `.github/workflows/**`. Not shipped — see below |

### Required status checks name JOBS, not the workflow

`status_checks` lists the names of **check runs**, and a workflow's check runs
are named after its **jobs** — never after the workflow. `ci.yml` is
`name: ci`, but it produces four checks:

```
secret and PII scan
shell syntax and shellcheck
tests (ubuntu-latest)
tests (macos-latest)
```

Configuring `ci` there is satisfiable by nothing: the pull request sits at
`BLOCKED` with every job green and no way forward. That is not hypothetical —
it is how this was found, on the pull request that introduced these rulesets.

Because the matrix is expanded into the names, changing the `os` list or
renaming a job breaks the rule until `status_checks` follows.
`tests/test-ruleset.sh` expands `ci.yml`'s job names and compares them with the
payload, so the drift fails in CI instead of on an unmergeable pull request.

### Which app a status check must come from

A check named without an app is satisfied by a status of that name from any app
or anyone with write access. `status_checks_integration_id` in a ruleset ties
all of its checks to one GitHub App. `default_branch` sets it to `15368`, GitHub
Actions on github.com, which runs `ci.yml`. To read the id behind each check:

```bash
gh api repos/OWNER/REPO/commits/BRANCH/check-runs --jq '.check_runs[] | "\(.app.id) \(.app.slug) \(.name)"'
```

A config without the key sends only the names, as before. `--enable` on an
existing ruleset replaces its whole check list, so that also **removes** an app
pin that the live ruleset has, including one set in the GitHub UI. A ruleset
takes one app: put checks that two apps report in two rulesets.

### Why `default_branch` requires zero approvals

The `pull_request` rule is on: every change to the trunk goes through a pull
request, with every `ci` job green, stale approvals dismissed on a new push, and threads
resolved. The PR is the audit record. What is deliberately *not* required is an
approving review.

This repo has one maintainer, and **GitHub does not let an author approve their
own pull request**. `pr_required_approvals: 1` on a solo repo therefore buys no
review at all — it blocks the only maintainer from merging to their own trunk.
The usual fix is to add that maintainer to `bypass_actors`, which trades a rule
that was never enforceable for a permanent hole in the fence, and a bypass
actor is exactly what [Bypass actors start shut](#bypass-actors-start-shut)
exists to avoid.

Raise it to `1` on the day a second maintainer can approve, and not before. An
organization fork with reviewers should do exactly that.

`naming_conventions` ships as `evaluate` on purpose: it records what it *would*
have blocked without blocking anything. Read the rule insights in the GitHub UI
for a few days, then change `enforcement` to `active`. A naming regex turned on
blind is the one that stops a release at the worst moment.

### The two naming patterns, and why they read as they do

`branch_name_pattern` is `^[a-z][a-z0-9._-]*/.+` — *any* lower-case prefix,
then something after the slash. Deliberately not a list of prefixes: branches
here are named by whatever made them (`claude/*` from Claude Code, `send/*`
from [`/gu-gh-fork-sync`](claude-skills.md), `cursor/*` from Cursor), and an
enumerated list breaks the day a new tool appears. What the rule actually
catches is the bare, prefixless branch name.

`commit_message_pattern` requires a conventional-commits subject **or** a
`Merge …` one. Two things to know:

- It is a **change of convention, not a description of history.** 3 of the
  first 60 commits on `main` match it; the rest are imperative sentence case. A
  ruleset only evaluates commits being pushed, so nothing in the past is
  affected — but this is the rule with the most to report before it is safe to
  move off `evaluate`.
- The `Merge …` arm is load-bearing. Pull requests here land as merge commits,
  and `Merge pull request #18 from owner/branch` can never match a conventional
  prefix, so without it the rule would flag every merge GitHub itself creates.

`tests/test-ruleset.sh` pins the shapes both patterns must accept — a
Claude Code branch, a Cursor branch, a fork-sync branch, a PR merge commit —
and the shapes they must reject. A pattern that fights the tooling is a rule
that gets switched off, so it is checked rather than reasoned about.

Worktrees need no pattern of their own. A worktree lives in
`.claude/worktrees/<name>` ([Worktree flow](worktree-flow.md)) but its *branch*
is whatever `gu worktree add -b` was given — in practice `claude/*` — so the
branch rule above already covers it, and no ruleset can see a directory path.

`release_tags` matters more than it looks: another repo pins this one as a
submodule at a release tag (`gu pins` audits that), so moving a published tag
breaks every consumer, and that is also the shape a supply-chain attack takes.

### Not every rule works on every repo

Push rulesets — the three `repo_hygiene` keys — are **organization-owned
repositories only**. On a user-owned repo the API refuses them, whatever their
`enforcement` is set to: the refusal happens when the ruleset is created, so
`enforcement: disabled` does not make a push ruleset installable here.

`amit-varde/env` is user-owned, so **`repo_hygiene` ships commented out** in
[`config/branchset_rules.yaml`](../config/branchset_rules.yaml) rather than active. The
alternative — shipping it active and letting it fail — would mean every
`--enable-all` on this repo ends in a reported failure and a non-zero exit,
which teaches the reader to ignore the exit code of a governance tool. The
block is kept in full as comments because the intent is part of the policy; an
organization fork uncomments it and runs:

```bash
"$tools/gh_ruleset.sh" --conf config/branchset_rules.yaml --repo <org>/<name> --enable repo_hygiene
```

`tests/test-ruleset.sh` fails if a push ruleset is ever uncommented back into
the shipped file.

**Metadata pattern rules are refused on this repo too**, and that was verified
against the live API rather than assumed. `--enable naming_conventions` on
`amit-varde/env` returns:

```
422 Validation Failed: Invalid rule 'branch_name_pattern'
```

It is the rule family, not our regexes and not `evaluate` mode:
`commit_message_pattern` on its own is refused, and so is `branch_name_pattern`
with `enforcement: active`. Metadata rules need an organization or a paid plan.
So `naming_conventions` ships commented out for the same reason as
`repo_hygiene`, and `tests/test-ruleset.sh` still pins both patterns by
stripping the comment prefix back into a config — which also proves the
commented block has not rotted.

Where a rule is refused for any of these reasons, the script reports GitHub's
own refusal with the ruleset name and carries on with the rest; it does not
hide the refusal or stop the run. The run exits 1, and names what landed and
what did not.

### Bypass actors start shut

Every ruleset ships with an empty `bypass_actors`. A bypass list is the hole in
the fence. To open one, add a list item `actor_type:actor_id:bypass_mode`:

```yaml
  bypass_actors:
    - RepositoryRole:5:always
    - Integration:12345:pull_request
```

`actor_type` is `RepositoryRole`, `OrganizationAdmin`, `Team` or `Integration`;
`bypass_mode` is `always` or `pull_request`. An app's numeric id comes from:

```bash
gh api repos/OWNER/REPO/installations --jq '.installations[].app_id'
```

Keep the list minimal — repository admins for emergencies, and a release bot
whose own commits the rules would otherwise block.

### Adding a rule

Rule key names **are** GitHub's own rule `type` values, so the mapping is one
to one and invents no vocabulary. Nested API parameters are flattened with a
prefix, because the config subset is two key levels: `pr_*` become the
`pull_request` rule's parameters, `status_checks*` the
`required_status_checks` rule's. The full key list is in
`config/branchset_rules.yaml`'s own header, and `--show` prints exactly what a
given config produces.

An **unknown key is an error**, not a key that is ignored. A ruleset that
silently dropped `delteion: true` would leave a branch that only looks
protected, which is the whole failure this machinery exists to prevent. The
same goes for a boolean that is not `true` or `false`, a target that is not
`branch`/`tag`/`push`, and a ruleset whose every rule is off.

## The config format

The file is **parsed, not sourced**, so it cannot run commands. The accepted
subset is listed in its header: two levels of keys and lists, and every line
outside it is an error naming the file and the line, never a line that is
skipped. `lib/yaml-subset.bash` reads the same subset for env's own settings.

## The repo slug is not in the file

`config/env.conf` is this repo's one source of truth for it (`ENV_REPO`).
`gh_ruleset.sh` takes its target from `--repo` or from the repo holding `$PWD`.
A slug in the config would be a second copy to disagree with the first, and a
governance change applied to the wrong repo.

## How it fails, and how you recover

Each ruleset is applied on its own. One that GitHub refuses is reported with the
endpoint and GitHub's own message, and the remaining rulesets still run; the
closing summary names what landed and what did not, and the exit status is `1`.
There is no local state and nothing to roll back: a ruleset either exists on
GitHub or it does not. Applying by name is create-or-update, so an
**interrupted run is finished by repeating it**, and repeating a finished run
changes nothing.

## First time on a repo

1. Read what you are about to apply:

```bash
"$tools/gh_ruleset.sh" --conf config/branchset_rules.yaml --repo OWNER/NAME --enable-all --dry-run
```

2. Check your token can do it. Rulesets need admin rights on the repo:

```bash
gh auth refresh -s repo
```

3. Apply, then confirm from GitHub's side rather than from the script's output:

```bash
"$tools/gh_ruleset.sh" --conf config/branchset_rules.yaml --repo OWNER/NAME --enable-all
```

```bash
gh api repos/OWNER/NAME/rulesets --jq '.[].name'
```

Try it against a throwaway repo first. A wrong ruleset on a public repo is
visible to everyone and annoying to undo, and `--disable-all` is the way back.
