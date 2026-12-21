---
name: env-ssh
description: Interactively manage SSH config through the env repo - always checks and fixes ~/.ssh permissions first, then can check status, clean up old config backups and known_hosts.old files, copy <env>/skel/ssh/config to ~/.ssh/config (or ~/.ssh/config.env beside your own) and turn an old ~/.ssh/config.d link into a real folder, copy public keys (*.pub) to <env>/skel/ssh/pubkeys/ with the repo's one exporter (and undo an old adopt-keys that moved them into <env>/ssh/ and linked them back), write per-machine user/key settings to ~/.ssh/config.d/local.conf, add or edit a host (one ~/.ssh/config.d/<host>.conf per host, each Included by name), verify what ssh will actually use, and test a login. Asks before every change and backs up whatever it replaces. Use when the user says "/env-ssh", "fix my ssh config", "my ~/.ssh/config link is broken", "export my ssh public keys", "put my pub keys in the repo", "my ~/.ssh/id_rsa.pub is a broken link", "add an ssh host", "which key/user will ssh use for X", "ssh to my host uses the wrong key", or wants to undo or audit how ~/.ssh is set up from the repo.
argument-hint: "[status | install | keys | unkeys | user | host <name> | cleanup | verify [host] | test <host>]"
---

# Manage SSH config through the env repo

Goal: `~/.ssh` holds up-to-date copies of the env repo's SSH config, and `ssh`
resolves each host to the right user and key. Nothing in `~/.ssh` links into the
repo. Every change is shown first, confirmed, and reversible.

## Layout

| Path | In git | Role |
|---|---|---|
| `<env>/skel/ssh/config` | yes | Index; copied to `~/.ssh/config`, or to `~/.ssh/config.env` beside a config of the user's own. Lists every file by name, then `Host *` |
| `<env>/skel/ssh/config.d/hosts.conf.template` | yes | Starter comments; setup copies this to `~/.ssh/config.d/hosts.conf` when that file is missing |
| `<env>/skel/ssh/config.d/host.conf.template` | yes | Starting point for a host file |
| `<env>/skel/ssh/pubkeys/*.pub` | yes | The one place exported public keys live, named `<user>.<host>.<label>.pub`. Written **only** by `scripts/export-ssh-pub.sh` |
| `<env>/ssh/*.pub` | no | Leftovers from the removed `adopt-keys`. Nothing reads these; `release-keys` puts them back |
| `~/.ssh/config.d/` | - | A real folder: what the Includes read |
| `~/.ssh/config.d/local.conf` | - | The user's `User` / `IdentityFile`; Included **first**, so it wins |
| `~/.ssh/config.d/hosts.conf` | - | The user's host list: `Host`, `HostName`, shared options only |
| `~/.ssh/config.d/<host>.conf` | - | Optional extra host file, Included by name |

Rules to keep in mind:
- `skel/ssh/config` uses one explicit `Include config.d/<file>` line per file, never
  a wildcard. A file without an Include line is ignored; `status` flags it.
- Relative Includes resolve under `~/.ssh`, so they read `~/.ssh/config.d/`.
- ssh uses the **first** value per option. Never put `IdentityFile` under
  `Host *` in `local.conf`: with an explicit IdentityFile ssh stops trying its
  default keys, so every host gets only that key (that is the classic break: the
  key is `id_ed25519` but the remote side only has a different key registered).

## Paths (never hardcode them)

All work goes through the bundled script, which resolves paths itself:

```bash
S="<this skill's directory>/scripts/env-ssh.sh"
bash "$S" paths
```

| Name | Resolved from (first that applies) |
|---|---|
| `ENV_DIR` | `$ENV_SSH_ENV_DIR` · `$BU` (set by `env.sh`) · the repo holding this skill, if it has `env.sh` · the repo setup copied this skill from · `~/work/env` |
| `REPO_SSH` | `$ENV_DIR/skel/ssh`, or `$ENV_DIR/ssh` for a repo that layers its own config over env (shared config is `$REPO_SSH/config`) |
| `SSH_HOME` | `$ENV_SSH_SSH_HOME` · `~/.ssh` |
| `CONF_D` | `$SSH_HOME/config.d` |
| `USER_CONF` | `$CONF_D/local.conf` |

Use the paths `paths` prints in everything you show the user; don't assume
`/Users/<name>` or `~/work/env`. If `ENV_DIR` looks wrong (no `env.sh`, not a git
repo), ask for the right one and pass it as `ENV_SSH_ENV_DIR=<path>` on every call.

## Interaction rules

This skill is interactive. Ask with **AskUserQuestion** at each decision point:
- One question per decision; batch up to 4 independent ones in one call.
- 2-4 options, recommended option **first** with ` (Recommended)` appended; each
  description says what will change and, for the recommended one, why (from the
  status report).
- Don't add an "Other" option (the tool adds one). Use `multiSelect: true` for
  choosing keys or tasks.
- If AskUserQuestion is unavailable, print a numbered list, mark the
  recommendation, and wait.
- An argument picks the task directly (`keys` = export-keys, `unkeys` =
  release-keys, `user` = user-conf, `install` = install-config, `cleanup` = cleanup);
  skip the task menu then.

## 0. Permissions check (mandatory - every run, before anything else)

Run this on every invocation of the skill, whatever the argument, even for
`verify` or `status`. ssh silently ignores or refuses keys and configs with loose
permissions ("UNPROTECTED PRIVATE KEY FILE", "Bad owner or permissions"), so
every later step depends on this check.

```bash
bash "$S" perms        # exit 0 = all OK, 3 = issues found (dry run)
```

Show only the `FIX`/`BAD` lines (or "Permissions OK."). If there are `FIX` lines,
ask: `Fix them now (Recommended)` · `Skip for this run`. A fix only removes
access (`chmod`), so it is safe to recommend. On yes run `bash "$S" perms --apply`
(or hand the user that command if the sandbox blocks it), then run `perms` once
more to confirm. `BAD` (wrong owner) lines need `chown`: tell the user the exact
command - never run `sudo` yourself. If the user skips, carry on, but note the
issues again in the wrap-up.

## 1. Status (read-only - always run next)

```bash
bash "$S" status
```

Summarise it in a few lines: is `config` an up-to-date copy, older, edited,
missing, still a link, or the user's own file (and does it Include
`config.env`); is `config.d` a real folder or still a link; which Includes are present or `MISSING`, and any `NOT INCLUDED` file in
`config.d/`; which keys are already exported to `skel/ssh/pubkeys/`; any `.pub` in
`SSH_HOME` still linking into `<env>/ssh/` (a leftover from the removed
`adopt-keys`, and broken if that checkout has moved); whether every `.pub` has
its private key; whether `skel/ssh/pubkeys/*.pub` is tracked and `ssh/*.pub` ignored;
whether the repo config parses. Name each problem you see.

## 2. Pick tasks

Ask (multiSelect) which to do, pre-recommending the ones status shows are needed:

| Task | Recommend when |
|---|---|
| Install the repo's config into `~/.ssh` | `config` is missing, older, or a link; `config.d` is a link; or the user's own config does not Include `config.env` |
| Export public keys to `skel/ssh/pubkeys/` | a `.pub` in `SSH_HOME` has no matching file in `skel/ssh/pubkeys/` |
| Set my remote username and key (`local.conf`) | file missing, its key file missing, or it sets `IdentityFile` under `Host *` |
| Add or edit a host (`config.d/<host>.conf`) | user mentioned a host, or status shows a `NOT INCLUDED` file |
| Clean up old backups and `known_hosts.*` files | status reports any (do it after the other tasks, since they create backups) |
| Verify / test a host | always useful last |
| Undo an old `adopt-keys` (keys back to `~/.ssh`) | status shows a leftover link into `<env>/ssh/`, or the user asks |

## 3. Do each task: dry run → confirm → apply

Every change command is a **dry run by default**. For each task:
1. Run it without `--apply` and show the `would run:` lines.
2. Ask: `Apply (Recommended)` · `Skip`. For destructive-looking plans (replacing a
   regular file, a key collision) explain the backup that will be kept.
3. Run the same command with `--apply`.
4. **If it fails with "Operation not permitted"**, the sandbox is blocking writes
   to `~/.ssh`. Don't look for a way around it: give the user the exact command
   in a `bash` block, e.g. `bash "<S>" export-keys --apply`, wait for them to run
   it, then re-run `status` to confirm.

### Install the config

```bash
bash "$S" install-config [--force] [--apply]
```
This copies `<REPO_CFG>` to `~/.ssh/config` and makes `~/.ssh/config.d` a real
folder (a link from an older setup is copied whole, then swapped). If
`~/.ssh/config` is the user's **own file**, it stays: env's goes to
`~/.ssh/config.env` and `--apply` adds `Include config.env` as the first line
(an `Include` after a `Host` block only applies inside that block). A copy the
user has edited is kept; `--force` replaces it after a backup. Ask before
`--force`, and show the difference first (`diff <REPO_CFG> ~/.ssh/config`).

### Export public keys to `skel/ssh/pubkeys/`

```bash
bash "$S" export-keys [name.pub ...] [--apply]   # no names = every *.pub in SSH_HOME
```
This forwards to the repo's `scripts/export-ssh-pub.sh`, which is the only thing
that writes `skel/ssh/pubkeys/`. It **copies**: `~/.ssh` is left exactly as it was,
and no key is ever moved or replaced by a link. Each key lands at
`skel/ssh/pubkeys/<user>.<host>.<label>.pub`, and the comment inside the file is
replaced by that same stem, so an original `user@host` comment never reaches the
repo. Pass `--user`/`--host` through if the defaults (`$USER`, `hostname -s`)
are wrong.

Ask which keys (multiSelect, keys with no file in `skel/ssh/pubkeys/` preselected).
Never touch private keys.

Say this before applying, because it is the part people miss: **`skel/ssh/pubkeys/`
is tracked and this repo is public.** The script stages and commits nothing, so
nothing is published until a pull request adds the file - but the file name
itself carries the login name and the short hostname. If the user does not want
that, offer `--user`/`--host` with values they choose.

`setup-env.sh --authorize-keys` appends exactly these files to
`~/.ssh/authorized_keys`, so exporting a key is how it reaches other machines.

### Undo an old `adopt-keys`

`adopt-keys` is gone: it moved `~/.ssh/*.pub` into the git-ignored `<env>/ssh/`
and linked them back, so the keys never travelled with the repo, nothing read
them, and `~/.ssh` broke whenever that checkout moved. Running it now refuses
and names its replacements.

Anyone who ran it still has those links, and `status` lists them. Undo with:

```bash
bash "$S" release-keys [name.pub ...] [--apply]   # no names = every leftover
```
The key becomes a regular file in `SSH_HOME` again at mode 644 (`adopt-keys`
moved it with whatever mode it had, which could be 600) and the repo copy goes.

If the link is already **broken** because that checkout was moved or deleted,
the file is gone and this cannot recover it. It says so and prints the
regeneration command; run that instead, then export the key properly:

```bash
ssh-keygen -y -f ~/.ssh/<key> > ~/.ssh/<key>.pub && chmod 644 ~/.ssh/<key>.pub
```

### Username and key (`local.conf`)

Ask both in one AskUserQuestion call:
- Username: recommend the `User` already in `USER_CONF` if present, else
  `$USER`. Some sites require a different form (for example `first_last`
  instead of `first.last`); ask rather than assume.
- Key: list the private keys status found. Recommend the one the remote
  side is known to accept - that is whichever key is in the host's
  `authorized_keys`, not necessarily `id_ed25519`. Say why.

```bash
bash "$S" user-conf --user <u> --key <path> [--hosts "<patterns>"] [--force] [--apply]
```
`--hosts` defaults to `*`; pass a narrower pattern when you have one host
family in mind. The file sets `User` and
`IdentityFile` under that pattern only - never under `Host *`. Use `--force`
only after the user agreed to replace an existing file (a backup is kept). The
file is only on this machine; confirm with `status`.

### Add or edit a host

Each host has its own file, `<CONF_D>/<alias>.conf`, Included by name. Edit the
files yourself (normal file edits work):
1. Ask for alias, HostName, and anything non-default (port, ProxyJump, X11).
2. Copy `<CONF_D>/host.conf.template` to `<CONF_D>/<alias>.conf`.
   Keep its header block and fill it in: file path, one-line description of the
   host, `Included by: ~/.ssh/config  (Include config.d/<alias>.conf)`.
   `Host <alias> <fqdn>` and `HostName <fqdn>`.
3. Put **no** personal `User`/`IdentityFile` in it - those go in `local.conf`
   (widen its `Host` pattern with user-conf `--hosts` if needed) - because the
   repo is shared.
4. Add a comment line describing the host and `Include config.d/<alias>.conf`;
   without it ssh ignores the file. Ask where: in `<REPO_CFG>` under "2. Hosts"
   (then `install-config --apply`) if every machine should Include that name,
   or in `~/.ssh/config` for this machine only. Host blocks can also go in
   `<CONF_D>/hosts.conf`, which the repo config already Includes.
5. Check: `bash "$S" status` (no `NOT INCLUDED`/`MISSING`) and
   `bash "$S" verify <alias>`.
6. Offer to commit it with the /gu-git-push skill if the user wants.

### Clean up old backups and known_hosts files

Run this after the other tasks (they make fresh backups), and before the wrap-up.

```bash
bash "$S" cleanup [--keep N] [--delete] [--apply]
```
Covers `*.bak`, `*.bak-*`, `*.bak.*`, `*.old` and `known_hosts.*` in `SSH_HOME`
and `CONF_D`, including a `config.d.bak-*` folder an older setup left. It never touches `known_hosts` itself, keys, or
`google_compute_known_hosts` (gcloud's live file).

1. Run it as a dry run and show the list (each file with its date).
2. Ask both in one AskUserQuestion call:
   - **What to keep**: `Keep the newest backup of each file (Recommended)`
     (`--keep 1`, in case this session's change needs undoing) · `Remove them all`
     (`--keep 0`) · `Let me pick` (multiSelect of the listed files, then
     `mv`/`rm` just those yourself, backing nothing up twice).
   - **How**: `Archive to ~/.ssh/.env-ssh-archive/ (Recommended)` (reversible;
     delete the folder later) · `Delete permanently` (`--delete`; say it can't be
     undone).
3. Re-run with the chosen flags and `--apply`.

`known_hosts.old` is the copy `ssh-keygen -R` leaves behind; removing it is
safe. If the user wants stale host entries removed from `known_hosts` itself,
use `ssh-keygen -R <host>` per host after confirming each one.

### Verify and test

```bash
bash "$S" verify [host ...]   # no hosts = every concrete Host in the repo config
bash "$S" test <host>          # BatchMode login, 8s timeout; never prompts
```
Show `user@hostname` and the keys per host and flag missing keys. Ask before
`test`, because it connects to the remote machine. On failure, read the error:
- `Permission denied (publickey)` → wrong key or user; offer the user-conf task
  with the other key. If the key is simply not on the host yet, the public key
  has to be added to the host's `authorized_keys` first.
- `Could not resolve hostname` / timeout → network or VPN, not this config.
- `Bad configuration option` → show the line; fix it in the repo config
  (macOS-only options need `IgnoreUnknown` before them).

## 4. Wrap up

Re-run `perms` (new files such as backups or a rewritten `local.conf`
must be locked down too) and `status`, and report in a few lines what changed, where the backups are
(`*.bak-<timestamp>`), and anything left for the user to do. If repo files
changed (`skel/ssh/config`, `.gitignore`), say they are uncommitted and offer the
/gu-git-push skill. `local.conf` and `hosts.conf` are never committed.
