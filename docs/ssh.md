# SSH

[← README](../README.md)

## Layout

| In the repo | In git | Copied to | Role |
|---|---|---|---|
| `skel/ssh/config` | yes | `~/.ssh/config`, or `~/.ssh/config.env` beside your own | The index. Names every file ssh reads, in order, then the `Host *` defaults |
| `skel/ssh/config.d/host.conf.template` | yes | `~/.ssh/config.d/` | Starting point for a new host file |
| `skel/ssh/config.d/*.conf.gpg` | yes | decrypted into `~/.ssh/config.d/` | The published, encrypted form of a host file ([Privacy](privacy.md)) |
| `skel/ssh/pubkeys/*.pub` | yes | | Public keys published on purpose, one file per key, named `<user>.<host>.<label>.pub` ([Privacy](privacy.md)) |
| `ssh/*.pub` | no (git-ignored) | | Leftovers from the removed `/env-ssh adopt-keys`, which moved keys here and linked them back from `~/.ssh`. Nothing reads these; `/env-ssh release-keys` puts them back |
| `skel/ssh/perms.sh` | yes | `~/.ssh/perms.sh` | `~/.ssh` permission report; `--verify` / `--fix` |

Only on your machine, in `~/.ssh/config.d/`, a real folder:

| File | Role |
|---|---|
| `local.conf` | Your `User` and `IdentityFile`, written by `setup-env.sh` or `/env-ssh user` |
| `*.conf` | Your host files, plaintext |

If you already have a `~/.ssh/config` of your own, setup leaves it, installs
env's as `~/.ssh/config.env` and offers to add `Include config.env` as its first
line.

`skel/ssh/config` reads its files in this order:

```
Include config.d/local.conf          # 1. yours: User, IdentityFile
Include config.d/hosts.conf          # 2. one file per host
Include config.d/<alias>.conf
Host *                               # 3. defaults
```

How ssh reads these files:

- **The first value wins.** For each option, ssh keeps the first value it finds.
  `local.conf` is read first, so your user and key win over the host files. The
  `Host *` block comes last, so it only fills in options nothing above it set.
- **Only listed files count.** Nothing is picked up by wildcard, so a file in
  `config.d/` does nothing until `skel/ssh/config` has an `Include` line for it.
  `/env-ssh status` flags any file that isn't included.
- **Relative paths resolve under `~/.ssh`.** So `config.d/hosts.conf` means
  `~/.ssh/config.d/hosts.conf`, a file on your machine, not in the repo. A listed
  file that doesn't exist is skipped without an error.
- **No personal settings in host files.** Host files hold only shared settings:
  `HostName`, forwarding, keepalives. `User` and `IdentityFile` go in
  `local.conf`, because the repo is shared.

### Add a host

1. Copy `~/.ssh/config.d/host.conf.template` to `~/.ssh/config.d/<alias>.conf`
   and edit its header, `Host` and `HostName` lines.
2. Add `Include config.d/<alias>.conf` with a one-line comment that says what the
   host is:
   - a host to publish: in the repo's `skel/ssh/config` under "2. Hosts", then
     `./setup-env.sh --only ssh`;
   - a host only for this machine: in `~/.ssh/config`. The copy then counts as
     edited, so a later change to the repo's `skel/ssh/config` asks before replacing
     it.
3. Check it: `ssh -G <alias> | grep -E '^(user|hostname|identityfile) '`.
4. To publish it, run `./scripts/export-ssh-config.sh` and commit the
   `.conf.gpg` it writes - never the plaintext. It encrypts only the files the
   repo's `skel/ssh/config` Includes. See [Privacy](privacy.md).

Host files carry no hostnames or internal names into git unless you encrypt and
commit them on purpose. That is deliberate: this repo is public.

## `/env-ssh` (Claude Code skill)

The skill always checks `~/.ssh` permissions first, then asks which tasks to run.

| Task | Script command (`skel/claude/skills/env-ssh/scripts/env-ssh.sh`) |
|---|---|
| Check and fix permissions | `perms [--apply]` |
| Report how `~/.ssh` is wired, and which Includes exist | `status` |
| Copy the repo's ssh config into `~/.ssh` | `install-config [--force] [--apply]` (old name: `link-config`) |
| Only make `~/.ssh/config.d` a real folder | `install-conf-d [--apply]` (old name: `link-conf-d`) |
| Copy public keys to `skel/ssh/pubkeys/` (runs `scripts/export-ssh-pub.sh`) | `export-keys [name.pub ...] [--apply]` |
| Undo an old `adopt-keys`: leftover links back to real files at 644 | `release-keys [name.pub ...] [--apply]` |
| Set your user and key (`local.conf`) | `user-conf --user U --key K [--hosts P] [--apply]` |
| Archive old backups and `known_hosts.*` | `cleanup [--keep N] [--delete] [--apply]` |
| Show what ssh resolves / test a login | `verify [host]` / `test <host>` |

Change commands are dry runs until you add `--apply`. Paths come from
`ENV_SSH_ENV_DIR` (else `$BU`) and `ENV_SSH_SSH_HOME` (else `~/.ssh`).
`env-doctor` checks `~/.ssh` against the same `ENV_SSH_ENV_DIR`, so a repo
that layers its own `ssh/` on top of env is compared with its own files.

## Moving from the old layout

The old layout kept `~/.ssh/config.d/` as a real folder with
`00-env-user.conf`. The folder stays where it is; nothing Includes that file, so
ssh ignores it. Carry its `User`/`IdentityFile` into `local.conf` with
`user-conf`, using whichever private key the remote side already accepts.

A later layout linked `~/.ssh/config` and `~/.ssh/config.d` into the repo.
`setup-env.sh --only ssh` (or `install-config`) turns both into copies:
`config.d` is copied whole, `local.conf` and decrypted hosts included, then
swapped in for the link. The originals stay in the checkout, and the run names
them so you can delete them.

## Encrypted host files

A host file you want on every machine but not in public goes in as GPG:

```
./scripts/export-ssh-config.sh      # ~/.ssh/config.d/<alias>.conf -> skel/ssh/config.d/<alias>.conf.gpg
```

The passphrase is yours to keep in a password manager, never in this repo. On a
new machine, `setup-env.sh`'s ssh step decrypts every
`config.d/*.conf.gpg` into `~/.ssh/config.d/`, so the plaintext never lands in
the checkout. `skel/ssh/config` has to list the decrypted name with an `Include` line
or ssh will not read it.

## Keys

`skel/ssh/pubkeys/` is the one place exported public keys live. `./scripts/export-ssh-pub.sh`
copies each `~/.ssh/*.pub` to `skel/ssh/pubkeys/<user>.<host>.<label>.pub`, where
`<user>` is your login name, `<host>` the short hostname and `<label>` the key's
own file name, so `~/.ssh/id_rsa.pub` on host `mbp` becomes
`skel/ssh/pubkeys/amit.mbp.id_rsa.pub`. The name says which machine holds the matching
private key. The comment inside the file is replaced by that same stem, so an
original `user@host` comment never reaches the repo.

The files are tracked, but the script never stages or commits: publishing a key
is the deliberate act of opening a pull request that adds it.

```
./scripts/export-ssh-pub.sh --dry-run     # what it would write
./scripts/export-ssh-pub.sh               # ~/.ssh/*.pub -> skel/ssh/pubkeys/
./scripts/export-ssh-pub.sh id_rsa.pub    # just one key
```

Re-running is safe: a key whose stored bytes already match is reported
`unchanged`, and a rotated key is `updated` in place, since git holds the
previous bytes.

Private keys are never stored in this repo. `./scripts/install-ssh-keys.sh`
matches each `skel/ssh/pubkeys/*.pub` to a 1Password SSH Key item by fingerprint and
writes the private half back to `~/.ssh/<label>`, refusing anything whose
fingerprint does not match. `~/.ssh/perms.sh --verify` reports the modes
afterwards and `--fix` corrects them.

`setup-env.sh --authorize-keys` appends `skel/ssh/pubkeys/*.pub` to
`~/.ssh/authorized_keys`.

`/env-ssh export-keys` is the same export from inside the skill: it runs this
script, so there is one implementation of the naming, the comment scrub and the
"never stage, never commit" rule.

### The removed `adopt-keys`

`/env-ssh adopt-keys` used to **move** `~/.ssh/*.pub` into `ssh/` and symlink
them back. `ssh/*.pub` is git-ignored, so those keys never travelled with the
repo, and once `skel/ssh/pubkeys/` became the one export location nothing read them
either. What the command did leave was a `~/.ssh` that breaks the moment that
checkout is moved, renamed or pruned - a dangling `~/.ssh/id_ed25519.pub` is
enough to break `ssh-copy-id`, and tools such as `gcloud` and the 1Password
agent read those files too. The command is gone; running it now refuses and
names `export-keys`.

If you ran it, `/env-ssh status` lists the leftover links and
`/env-ssh release-keys --apply` undoes them: each key becomes a regular file in
`~/.ssh` again at mode 644, and the repo copy goes. `adopt-keys` moved the file
with whatever mode it had, so this is also how a key stuck at 600 gets fixed.

A link whose target is already gone cannot be recovered - the only copy went
with that checkout. `release-keys` says so and prints the way back:

```
ssh-keygen -y -f ~/.ssh/<key> > ~/.ssh/<key>.pub && chmod 644 ~/.ssh/<key>.pub
```

`ssh/*.pub` stays git-ignored: it still guards those leftovers, and anything
dropped there by hand.

Prefer a separate key per account: one public key reused everywhere lets anyone
correlate your accounts. See [Privacy](privacy.md).
