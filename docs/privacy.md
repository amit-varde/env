# Privacy

[← README](../README.md)

This repo is public. Everything in it is meant to be readable by anyone, which
means the interesting question is not "what is in it" but "what keeps the rest
out". This page is that answer.

## What must never be committed

| Never | Instead |
|---|---|
| Private keys (`id_*`, `*.pem`, `*.key`) | 1Password; `scripts/install-ssh-keys.sh` writes them to `~/.ssh` |
| Employer, project, customer or internal host names | `.blocklist.local`, and `~/.zshrc.local` for anything in your shell |
| An employer's name or work address as a commit's author or committer | `identities.yaml` lists the identities allowed here; set `user.email` per machine |
| Internal hostnames and addresses in SSH config | `ssh/config.d/*.conf` (git-ignored), published only as `*.conf.gpg` |
| Tokens, API keys, passwords | A secrets manager or the OS keychain, never an rc file or `settings.json` `env` |
| Absolute home paths (`/Users/you`, `/home/you`) | `$HOME` |
| Your email address | `git@`, `you@` or a `users.noreply.github.com` address |
| `~/.claude.json`, `.credentials*`, `projects/`, `history`, `todos/`, `shell-snapshots/`, `statsig/`, MCP configs with tokens | Nothing: these are not portable, and the export scrubber refuses to copy them |

`.gitignore` already excludes the obvious shapes (`_review/`, `*.local`,
`ssh/config.d/*.conf`, `id_*` except `*.pub`, `*.pem`, `*.key`, `.env*`), but
`.gitignore` only stops a file being added by accident. The scan is what stops
the content.

## The scan

One engine, `env-scan` from the published [gu package](gu.md), behind every entry
point: `env-scan` on the command line, `./scripts/scan.sh`, the pre-commit hook,
and CI. Its patterns are [good-utils' `lib/scan-patterns.bash`](https://github.com/amit-varde/good-utils/blob/main/lib/scan-patterns.bash).
The scrubbers here read env's own copy, `lib/scan-patterns.bash`: add a pattern
in both, or the gate and the scrubbers drift apart.

Five categories:

| Category | What it flags |
|---|---|
| `secret` | Private-key blocks, and AWS, GitHub, Slack, Google, OpenAI-shaped and JWT tokens |
| `assign` | A `key`/`token`/`secret`/`password`/`credential`/`auth` assignment whose value looks literal |
| `abs-path` | `/Users/<name>` or `/home/<name>`, unless the name is a known placeholder (`yourname`, `runner`, `ubuntu`, …) |
| `email` | Any address, unless it is a placeholder or a `noreply` / `users.noreply.github.com` / `openssh.com` address |
| `blocklist` | Your own terms from `.blocklist.local` |

It reports the file and line only, never the matching text, so its own output is
safe to paste. A line with `env-scan:ignore` in it is skipped. Narrow a run with
`--only`/`--skip`, and use `--staged` for staged changes alone.

```bash
env-scan                      # everything git would commit
env-scan --only secret        # one category
env-scan --skip email         # all but one
```

## The scan that reads commits, not files

`env-scan` reads file **content**. It never looks at who made a commit, and
for a long time nothing did — which is how an employer's name and work email
address reached this repo's history in the author and committer fields of eight
commits on `main`, and in three merge subjects, while every content scan
reported the tree clean. A content scanner cannot see a field that is not in a
file.

`env-scan-commits` closes that hole:

| Check | What it flags | Needs the blocklist? |
|---|---|---|
| `identity` | An author or committer not listed in `identities.yaml` | No |
| `message` | A subject or body matching a term in `.blocklist.local` — a fork name in a merge subject, an employer address in a `Co-Authored-By` trailer | Yes |

Four properties worth knowing, because each is a deliberate choice:

- **It is an allow list, not a block list.** A block list only stops the
  employers you already thought of. Listing the handful of identities that are
  correct fails closed for every other one, including the ones that do not
  exist yet.
- **It scans the range, never all of history.** Only the commits a push or
  pull request *adds*. The commits already on `main` cannot change without
  rewriting a published branch, and a gate that was permanently red over them
  would be switched off within a day.
- **It never prints the offending value**, only the commit and which field.
  CI logs on a public repo are public, so a gate that echoed the address would
  publish the string it exists to keep out. A test in good-utils asserts this,
  so it stays true.
- **The identity half needs no secret**, so unlike the `blocklist` category it
  runs on pull requests from forks too. That matters: a fork is exactly where
  this repo's employer identity came from, and repository secrets are never
  available to a fork's pull request.

```bash
env-scan-commits                            # origin/main..HEAD
env-scan-commits --range HEAD~5..HEAD
```

`identities.yaml` is tracked, unlike `.blocklist.local`, because every identity
it names is already public in this repo's history. There is nothing to hide,
and a git-ignored policy file would not reach a fork's pull request.

Note what this gate does **not** do: it is CI-side only. The pre-commit hook
checks staged content, so a commit made with the wrong `user.email` is caught
when it is pushed, not when it is made. Setting `user.email` correctly on each
machine is still the first line of defence.

### Your own terms

`blocklist.example` is a template, not a live blocklist: copy it.

```bash
cp blocklist.example .blocklist.local
```

One case-insensitive extended regex per line — your employer, products,
internal projects, host and domain names. `.blocklist.local` is git-ignored,
which is unavoidable: a public repo cannot carry the list of names it must not
mention. Two consequences worth being clear about:

- **Without it, the blocklist category does nothing.** The other four categories
  still work. The scan says `no .blocklist.local so no blocklist check` — but
  only on a clean run, and not under `-q`. A run that reports findings does not
  mention the category it skipped, so a green-looking scan is not evidence that
  your own terms were checked.
- **One list serves every worktree of the repo.** The file does not travel
  into a linked worktree, because it is git-ignored. `blocklist_file` in
  `lib/scan-patterns.bash` therefore falls back to the list in the same repo's
  main working tree, so you keep one list and every worktree is covered. A
  worktree's own `.blocklist.local` still wins if you put one there.

  This was a real hole until 2026-12-09, not a hypothetical one: the category
  was skipped in every linked worktree, while the working rules say to do all
  work in a worktree — so it was skipped in the normal case and the scan still
  reported clean. The fallback resolves the main working tree with git, from
  the directory being scanned, so it can only ever reach the same repo; it is
  not the `$BU` fallback the library warns against, which could point at any
  checkout. `tests/test-blocklist-worktree.sh` holds it in place.
- **CI cannot see it.** Add the same list as a repository secret named
  `ENV_BLOCKLIST` (Settings → Secrets and variables → Actions) and the workflow
  writes it before scanning. Secrets are not available to pull requests from
  forks, so on those runs the blocklist category is skipped. The secret is a
  second copy of the list and does not update itself: edit the file and the
  secret in the same sitting, or CI silently checks a stale list.

```bash
grep -vE '^[[:space:]]*(#|$)' .blocklist.local | gh secret set ENV_BLOCKLIST -R <owner>/<repo>
```

The pre-commit hook on your own machine is therefore the real gate for your own
terms. CI is the backstop for everything else.

## The two gates

**Pre-commit hook.** `setup-env.sh --only hooks` installs it. It runs
`env-scan --staged` and refuses the commit on any finding, or when `env-scan` cannot be found:

```
git commit -m "..."        # refused, with the file and line
git commit --no-verify     # bypasses it
```

`--no-verify` exists, which is exactly why there is a second gate.

**CI.** `.github/workflows/ci.yml` runs the full scan on every push to `main`
and every pull request, so anything committed with `--no-verify` is caught
before it merges. It runs `env-scan-commits` in the same job, which is the
only gate on commit metadata — the hook cannot be that gate, because it checks
what is staged rather than who is about to be recorded as the author. The same workflow proves the hook still works, by installing
it in a throwaway repo and checking that a commit carrying a fake AWS key is
refused — a change that quietly disables the hook fails the build.

## Exporting your real files

The scrubbers never write into the tracked tree (public keys are the one
exception). They write to `_review/`, which is git-ignored, and you decide what
moves.

```bash
./scripts/export-claude.sh                    # ~/.claude      -> _review/claude/
./scripts/export-dotfiles.sh                  # your rc files  -> _review/dotfiles/
./scripts/export-ssh-pub.sh                   # ~/.ssh/*.pub   -> ssh/pubkeys/
```

- `export-claude.sh` copies an allowlist only (`CLAUDE.md`, `settings.json`,
  `agents`, `commands`, `skills`, `output-styles`) and strips `env`,
  `apiKeyHelper`, the AWS credential helpers, `mcpServers` and any permission
  rule mentioning an absolute path or a secret word. It keeps `hooks` and tells
  you to read them, because a hook command can embed anything.
- `export-dotfiles.sh` works line by line, replacing each dropped line with
  `# [removed: <reason>]` and rewriting `$HOME` paths. The reasons go to
  `<name>.removed.txt` as a line number and a category — never the text of the
  line, since that file would otherwise hold the secret it just removed.
- `export-ssh-pub.sh` is the one scrubber that writes into the repo, into
  `ssh/pubkeys/`. It renames each key's comment to the file name, so a key's
  `user@host` label does not leak, and never reads a private key. It writes the
  working tree only: it never stages or commits, so publishing a key is the
  deliberate act of opening a pull request that adds it.

Then read `_review/`, move what you want into `claude/` and `dotfiles/`, and run
the scan.

## SSH host config

Host files are per-host, under `~/.ssh/config.d/`, outside the repo. The
published form is `ssh/config.d/*.conf.gpg`.

```bash
cp ~/.ssh/config.d/host.conf.template ~/.ssh/config.d/myhost.conf
$EDITOR ~/.ssh/config.d/myhost.conf
# add:  Include config.d/myhost.conf   to the repo's ssh/config
./scripts/export-ssh-config.sh        # -> ssh/config.d/myhost.conf.gpg
./setup-env.sh --only ssh
```

`ssh/config` is an explicit index: a file in `config.d/` does nothing until
`ssh/config` lists it. `setup-env.sh`'s ssh step decrypts every `*.conf.gpg`
into `~/.ssh/config.d/` and warns when `ssh/config` has no `Include`
line for the result.

Keep the passphrase in a password manager, never in this repo. For a run with no
terminal, point `SSH_CONFIG_PASS_FILE` at a file holding it; without a terminal
and without that variable, the ssh step skips decryption rather than hanging.

Host files hold shared settings only. `User` and `IdentityFile` are yours and go
in `~/.ssh/config.d/local.conf`, which is never published and which `ssh/config`
includes first, so it wins.

## SSH keys

Private keys stay in 1Password.

```bash
./scripts/install-ssh-keys.sh --dry-run
./scripts/install-ssh-keys.sh
~/.ssh/perms.sh --verify              # add --fix to correct the modes
```

It matches each `ssh/pubkeys/*.pub` to a 1Password SSH Key item **by fingerprint**,
writes the private half to `~/.ssh/<label>` at mode 600, re-checks the
fingerprint afterwards and refuses on a mismatch, overwrites its temporary file
before deleting it, and leaves an existing key alone when the fingerprint
already matches.

Prefer a separate key per employer or account. One public key reused everywhere
is a stable identifier that lets anyone correlate your accounts, and
`ssh/pubkeys/` is public.

**The file names carry your login name and machine name on purpose.**
`ssh/pubkeys/<user>.<host>.<label>.pub` is what tells you which machine holds the
matching private key, and that is the whole point of the layout — but it also
publishes `$USER` and the short hostname to anyone who clones the repo, which the
older `<label>-<alg>` names did not. `env-scan` will not flag it: these are
file names, not absolute paths. Pass `--user` and `--host` if you want different
values, and read the diff before you merge the pull request that adds a key.

`setup-env.sh --authorize-keys` appends `ssh/pubkeys/*.pub` to
`~/.ssh/authorized_keys`. It is off by default because it grants login to
whoever holds the matching private keys.

`ssh/pubkeys/` is the only path into that list, and `scripts/export-ssh-pub.sh`
(or `/env-ssh export-keys`, which runs it) is the only thing that writes there.
The skill's old `adopt-keys` wrote the git-ignored `ssh/*.pub` instead, so a key
could be "in the repo" and never be published or authorized; that command is
gone and `/env-ssh release-keys` undoes it. See [SSH](ssh.md#the-removed-adopt-keys).

## If something did get committed

Treat it as disclosed. A public repo is cloned, cached and mirrored, so removing
the file in a later commit does not unpublish it.

1. Rotate first: revoke the key or token, change the password. That is the only
   step that actually helps.
2. Add the term to `.blocklist.local` (and to the `ENV_BLOCKLIST` secret), or
   the identity to `identities.yaml`, so it cannot come back.
3. Only then worry about history.

Step 3 is last because it rarely achieves what people expect. Rewriting a
published branch does not unpublish anything: GitHub keeps serving a commit by
its SHA after the branch that held it is deleted, and every pull request keeps
a permanent `refs/pull/N/head` that a force-push does not touch. Removing the
commits from a branch's graph is not the same as removing them from GitHub.
Purging the rest needs GitHub Support, who [act only where the risk cannot be
mitigated by rotating a credential](https://docs.github.com/en/authentication/keeping-your-account-and-data-secure/removing-sensitive-data-from-a-repository)
— and only once no fork still holds the data.

So for something that cannot be rotated, such as a name, the honest order is:
stop it recurring, delete the forks and accounts that still show it, and treat
the history as disclosed.
