# Changelog

## Unreleased

## v0.6.1

### Fixes
- fix(setup): replacing `~/.zshrc`, `~/.bashrc` or `~/.cshrc` keeps the `env.sh` block setup added, and a copy that differs only by that block is no longer reported as your edit. Before this, `--only dotfiles` could leave new shells with no environment; if that happened, run `./setup-env.sh --only shell`

## v0.6.0

### Breaking
- feat!: a project's `./.env` is no longer sourced without approval unless `ENV_AUTOLOAD=1`; unset asks y/N and remembers the answer. `setup-env.sh` adds `ENV_AUTOLOAD=1` to your rc block, which keeps loading without asking. Run `./setup-env.sh --only shell` after pulling
- feat!: SSH host files are no longer published. `setup-env.sh` no longer decrypts `skel/ssh/config.d/*.conf.gpg`, and `scripts/export-ssh-config.sh` is gone. Keep hosts in `~/.ssh/config.d/hosts.conf`; setup copies a starter template there only when that file is missing
- feat!: the Claude Code plugin is `gu@good-utils`, not `gu@gu`, because the good-utils marketplace was renamed. Run `env-install gu` on each machine: it removes the old marketplace, adds it again and keeps your `wtf.yaml`. Scripts or settings that name `gu@gu` need the new id

### Features
- feat(claude): shared `skel/claude/settings.json` reopens the sandbox paths git, `gh`, signing, and this repo's `~/.config/env` need, and takes SSH git, `git rm`, branch rename, and `brew` out of the sandbox when they run as standalone commands
- feat(cursor): `setup-env.sh` asks (default yes) whether to open new Cursor and VS Code terminals in the editor area, and sets `terminal.integrated.defaultLocation` to `editor` in each editor's user `settings.json`. The same key is in `skel/cursor/settings.json`
- feat(cursor): the same setup step also asks (default yes) about Cmd+T opening a pinned editor terminal, hiding the minimap, turning off preview tabs, starting with no editor, autosave with Markdown preview, and format on save
- feat(cursor): setup also asks (default yes) to keep Explorer on the left and open Claude Code in the right sidebar (`claudeCode.preferredLocation`: `sidebar`)
- feat(vscode): setup asks Preferred VS Code AI plugin (`copilot` | `claude` | `chatGPT`, default `claude`), binds Cmd+Ctrl+I to that plugin, and hides Copilot Chat when Claude or ChatGPT is chosen
- feat(shell): `cd` into a project activates its `.venv` or `venv` and deactivates it on leaving; `env-allow` and `env-deny` manage approvals; names in `config/autoload.yaml`
- feat(tools): `env-install graphify` installs [graphify](https://github.com/Graphify-Labs/graphify) (`uv tool install graphifyy`, else `pipx`) and registers its `/graphify` Claude Code skill; `env-install caveman` runs [caveman](https://github.com/JuliusBrussee/caveman)'s `npx @caveman-ai/cli@latest` (Node 22.13+, interactive, so it is skipped with the command printed when there is no terminal). Both are in `INSTALL_ORDER` after `gu`, so the menu, `--list`, `env-toolcheck` and the manifest list them. Package names and the Node floor are in the new `config/ai-tools.yaml`
- feat(alias): `clean-bak-files` deletes `*.bak` and `*.bak-*` files in the current directory, hidden ones too
- feat(alias): `dl` and `docs` jump to Downloads and Documents
- feat!: your dotfile variants (`.alias`, `.exports`, `.env.*` ...) load from `~/.config/env/`, not from your home folder. Move them there; `setup-env.sh --only dotfiles` names each one
- feat!: the `env dotfiles` block leaves `~/.zshrc` and `~/.bashrc` (`env.sh` loads the files); csh code moves to `~/.config/env/dotfiles.csh`
- feat!: for a macOS bash login, `~/.bash_profile` only sources `~/.bashrc`
- feat(shell): settings in `~/.config/env/settings.sh` are read before the modules
- feat(setup): the shell step also adds the `env.sh` line to `~/.bashrc` when it exists, so a non-login bash loads the environment
- feat(setup): `setup-env.log` and `setup-env.manifest` live in `~/.config/env/`; the old `~/.setup-env.*` files are moved once
- fix(setup): `ENV_AUTOLOAD=1` is added above an `env.sh` source line that has no setup marker
- feat(shell): an interactive shell sources `./.env` at start and after `cd`, and prints `loading local .env at <pwd>`
- feat(shell): `bckup`, `env-install`, `pydev-install` and `gu-update-all` load from `lib/`, so a stale `~/.config/env/aliases` copy cannot keep an old version of those functions
- feat(claude): add the `karpathy-guidelines` skill and a "Coding behavior" section in `skel/claude/CLAUDE.md.example`, from [andrej-karpathy-skills](https://github.com/multica-ai/andrej-karpathy-skills) (MIT). Cursor reads the skill from `~/.claude/skills`
- feat(cursor): `cursor-sync rules [DIR...|--all]` copies the rules in `skel/cursor/rules/` (the Karpathy guidelines) into projects' `.cursor/rules/`, since Cursor has no user-level rules file
- feat(scan): `config/identities.yaml` allows `Claude <noreply@anthropic.com>`, so commits a Claude session pushes to a branch pass `env-scan-commits` without being rewritten first

## v0.5.0

### Features
- feat(alias): `brewup` runs `brew update && brew upgrade`
- feat(release): `release.yaml` is back, with only the version scheme. `/gu:release` suggests the next version from it again; #59 had removed the file, so the suggestion read `(none)`
- feat(shell): `env-reconcile` says which copies setup made from `skel/` should come back into the checkout, and `--import` writes only the ones that are a local edit of an unchanged repo file

## v0.4.0

### Breaking
- feat!: `gu` and the shell tools come from the published gu package; env no longer carries copies of them (#56)
- feat!: setup copies files into your home directory and links nothing into the repo. Run `./setup-env.sh` right after pulling: links an older setup made can dangle until you do (#58)
- feat!: remove what env still duplicated from good-utils:
    - `gu-push` and `gu-update`. Use `gu push` and `gu update`, or the `/gu:*` skills. The `gu-*` and `wt*` aliases stay and call the packaged `gu`; `gu-update-all` is now a function.
    - `create_release.sh`, `pin-env-repo.sh` and their libraries. Release with `/gu:release`, audit a pin with `gu pins`. This file is now written by hand.
    - `tools/gh_ruleset.sh`, `tools/gh_pr_template.sh` and the pull request templates. Use the copies in the gu package.
    - `lib/scan-patterns.bash`, `scripts/scan.sh` and `blocklist.example`. Run `env-scan`; the export scripts read the package's patterns.
    - A repo that pins env as a submodule and uses any of these must move to good-utils before it moves its pin.
- feat!: the repo root is reorganized. Run `./setup-env.sh` right after pulling.
    - `claude/`, `cursor/`, `dotfiles/` and `ssh/` are under `skel/`; `.ssh/perms.sh` is `skel/ssh/perms.sh`.
    - `env.conf`, `gu.yaml`, `identities.yaml` and `gh/branchset_rules.yaml` are under `config/`. `env-scan-commits` in this repo now needs `--conf config/identities.yaml`.
    - `gh/workflows/*.yml` are `.github/caller-templates/*.yml`.
    - `alias` is `skel/dotfiles/alias`. Setup copies it to `~/.config/env/aliases`, and `env.sh` sources that copy last (the repo file when there is none).
    - The `scripts/install.sh` and `tools/install_all.sh` shims are gone. Run `./setup-env.sh`.
    - Your untracked files stay where they were (`ssh/`, `claude/`) and stay git-ignored. A repo that layers its own `ssh/` over env keeps working.
    - A repo that pins env and reads any of these paths must update them before it moves its pin.

### Features
- feat(shell): the aliases are a file under `skel/` that setup copies into your home directory
- feat(tools): `env-install gu` installs, updates or reinstalls gu and its Claude Code plugin; setup's `gu` step runs the same installer
- feat(tools): `tools/install_git.sh` installs Homebrew's git in place of the Xcode stub (#46)

### Fixes
- fix(ruleset): `config/branchset_rules.yaml` names the app a required status check must come from, so a check of the same name from anyone else no longer satisfies it (#54)
- fix(alias): `env-install` accepts a tool name or shorthand together with options, so `env-install gu --mode update` works; it used to fail with `Unknown option or argument`
- fix(alias): `clean-temp-files` removes what matches under zsh when another of its patterns matches nothing; it used to delete nothing. It now skips directories silently and no longer deletes extra file names given to it
- fix: zsh no longer prints `no matches found` at every login when `$WORK` has no directories in it

The release tooling changes made after v0.3.0 (#47 to #50 and #53) are not listed: #59 removed that tooling from env. Release with `/gu:release`.

## v0.3.0

### Breaking
- fix(gu br)!: require proof that origin's branch is merged before deleting it #43 https://github.com/amit-varde/env/pull/43 2026-12-11
    Stacked on #40. Merge that first; this PR then needs `main` as its base.

### Features
- feat(gu ci): add gu-actions list, and correct drifted docs #42 https://github.com/amit-varde/env/pull/42 2026-12-11
    Adds `gu-actions list`: what you can do with GitHub Actions in this repo right now, with the command for each. Read-only.
- feat(gu update): switch branches while updating with --to #41 https://github.com/amit-varde/env/pull/41 2026-12-11
    Adds branch switching to updates.
- feat: ship an optional model routing rule for Claude Code #36 https://github.com/amit-varde/env/pull/36 2026-12-10
    Adds an **optional** model routing policy for Claude Code: a rule file under `claude/rules-available/`, a documented `CLAUDE_CODE_SUBAGENT_MODEL` snippet, and `env-doctor` reporting for both. Everything is off by default — installing or updating env does not change how anyone's models are chosen.
- feat(scan): gate commit author and committer identities #35 https://github.com/amit-varde/env/pull/35 2026-12-09
- feat: colour and customise the shell prompt #33 https://github.com/amit-varde/env/pull/33 2026-12-09
    Set the colours and layout of your shell prompt, in bash and zsh, without
    editing any file by hand. A new shell now shows the user in yellow, `@host` in
    green and the last directory in white, with `" : "` between them — and
    ```bash
    env-prompt --list-colors          # the tokens to choose from
    env-prompt --preview zsh          # draw it, without changing any shell
    env-prompt --set user=red path=208
    ```
    changes it. Before this, the prompt was a hardcoded colourless `PS1=` line in
    each of the three rc templates, and the only way to change it was to edit them.
- feat(gu release): warn on default branch, missing CI and version files #32 https://github.com/amit-varde/env/pull/32 2026-12-08
    `gu release` gains advisory `WARN <name>: <why>` lines that the `/gu-release` skill reads before tagging. None of them stops the command. All of them read `origin/<target>`, the commit a tag would land on, not the working tree.
    - **default-branch**: the target isn't `main`/`master`, or `origin/HEAD` is a working branch (`feature/*`, `claude/*`, `fix/*`), even with `--target main`.
    - **no-ci**: `origin/<target>` has no `.github/workflows/*.yml` or `*.yaml`.
    - **version files**: `version-files: path=value ...` for `pyproject.toml` `[project].version`, `__version__` in `src/*/__init__.py` or `*/__init__.py`, `package.json` `"version"`, `Cargo.toml` `[package].version` and `VERSION`. `WARN version-mismatch` fires when they disagree, and `/gu-release` then stops before tagging. `WARN version-not-bumped` fires when none equals the suggested version. Parsing uses grep, sed and awk only, for hosts whose newest python is 3.6.
    Docs: `claude/skills/gu-release/SKILL.md` steps 1 and 4, `docs/gu.md`, `docs/setup.md` and `README.md`. CI runs the new test.
    The shared bump/notes module this was planned with is already on main (`release-notes.bash`, #25), so it isn't part of this PR.

### Fixes
- fix(gu br): say what happened to each half when origin refuses a delete #40 https://github.com/amit-varde/env/pull/40 2026-12-11
- fix(gu): restore permissions on unlock, survive interrupted locks, push PRs through gu push #39 https://github.com/amit-varde/env/pull/39 2026-12-11
    Fixes three safety gaps in the `gu` kit.
- fix(scan): one blocklist per repo, and resolve the blocklist/allow-list contradiction #37 https://github.com/amit-varde/env/pull/37 2026-12-10
    Follow-up to #35, which landed the commit-identity gate. One policy decision,
    one bug fix, and the docs for both.

### Other
- docs: name the model-routing test in the README tests table #38 https://github.com/amit-varde/env/pull/38 2026-12-10
    One line in `README.md`: the `tests/` row now names `test-claude-rules-link.sh` alongside the other scripts it names individually. No code, no CI, no behaviour.
- Scrub employer, client and vendor names from the public repo #34 https://github.com/amit-varde/env/pull/34 2026-12-08
    Employer, client and vendor names are gone from `docs/claude-review.md` and the three Claude workflow files, replaced by generic descriptions of the same pattern. Two links to a **private** repo are removed. The two genuine false positives in `tests/test-export-ssh-pub.sh` are marked `env-scan:ignore`. No behaviour changes.


## v0.2.0

### Features
- feat: add a reusable Claude pull request review workflow #29 https://github.com/amit-varde/env/pull/29 2026-12-07
- feat: open a release pull request before tagging #27 https://github.com/amit-varde/env/pull/27 2026-12-06
    - `create_release.sh` writes `CHANGELOG.md` and opens one pull request titled `Release vX.Y.Z` before it tags.
    - `--pr 12, 34` chooses the included pull requests. With no `--pr`, the set is everything merged after the last release pull request.
    - The script waits until the four required checks finish, merges that pull request, and tags the merge commit. A re-run finishes the same pull request instead of opening another.
- feat: add gu push, and a kit-wide -f that takes the defaults #24 https://github.com/amit-varde/env/pull/24 2026-12-05
    `gu push` — commit the working tree and push it to a safe branch, from a shell, a
    script or CI. Before this, `/gu-push` was the only skill in the kit doing its own
    git work: the steps lived as prose in `SKILL.md` and were reachable from nowhere
    else. `bin/gu-push` is its interactive side (plan → one question → act), and
    `gu push -f` does the whole thing with no questions.
    Second, `-f` (`--force-defaults`) — "don't ask me" — on **every** `gu` command.

### Fixes
- fix: the release query indexed the pull request number #28 https://github.com/amit-varde/env/pull/28 2026-12-07
    `./create_release.sh` can read the pull requests it is about to release, and an untracked local AI Hero install (`.agents/` and `skills-lock.json`) no longer fails the worktree gate. Those two paths are moved aside for the gate and put back before the release pull request, and also if the run stops earlier.
- fix: remove adopt-keys, export public keys through the one exporter #23 https://github.com/amit-varde/env/pull/23 2026-12-04
    Follow-on to #22. Stacked on `fix/ssh-pub-keys`, so until #22 merges this PR
    shows its commits too; afterwards only the one commit here remains.
- fix: export ssh public keys to ssh/pubkeys/<user>.<host>.<label>.pub #22 https://github.com/amit-varde/env/pull/22 2026-12-04
    Exported SSH public keys lived in **two** places with two naming schemes, and only one of
    them was ever read:
    | Before | Written by | Tracked? | Read by |
    |---|---|---|---|
    | `.ssh/keys/<label>-<alg>.pub` | `scripts/export-ssh-pub.sh` | committed | `ssh_authorize_keys`, `install-ssh-keys.sh` |
    | `ssh/<name>.pub` | `env-ssh.sh adopt-keys` | git-ignored | **nothing** |
    So a key adopted with `/env-ssh adopt-keys` was exported and still never reached
    `~/.ssh/authorized_keys`. And `.ssh/keys/amit-varde-rsa.pub` named the key's *algorithm*,
    which says nothing about which machine holds the matching private half.
- Fix the CI gate's blind spot and the lint-gate check's hidden dependency #15 https://github.com/amit-varde/env/pull/15 2026-12-03

### Other
- docs: add the changelog the release page links to #30 https://github.com/amit-varde/env/pull/30 2026-12-07
    `CHANGELOG.md` exists, with the `# Changelog` heading `create_release.sh` inserts each release under. The link in `docs/release.md` resolves.
- install-aihero-skills #26 https://github.com/amit-varde/env/pull/26 2026-12-06
    - Add `tools/install_aihero_scripts.sh` to install, update, reinstall, or uninstall five AI Hero skills in another git repo.
    - Keep it out of `INSTALL_ORDER`, so `tools/install.sh` does not run it on this machine.
    - Cover the modes in CI with a fake `npx`, and document the script in the setup guide and the README.
- aihero-based-repo-arch-review #25 https://github.com/amit-varde/env/pull/25 2026-12-06
    - Share one release-notes module and one release-tag module, so `gu release`, `create_release.sh`, and `pin-env-repo.sh` stop carrying their own copies of bump, grouping, tag peel, and version filter.
    - Let the update plan decide the bucket and the submodule depth, and parse submodule paths that contain spaces.
    - Lock required status checks against the ruleset payload GitHub receives, and share one answer for whether a path is the main checkout.
    - Make CI and the release lint gate both call `scripts/shell-files.sh --lint`, so the shellcheck flags live in one place.
- Make repository governance a file in the repo: rulesets and PR templates #21 https://github.com/amit-varde/env/pull/21 2026-12-03
    Repository governance stops being hand-configured in the GitHub UI and becomes
    version-controlled config: `gh/branchset_rules.yaml` plus `tools/gh_ruleset.sh`
    apply branch and tag rulesets to any repo, and `tools/gh_pr_template.sh`
    installs the pull request templates the same way.
- Wait out a CI run that has not finished, instead of refusing #20 https://github.com/amit-varde/env/pull/20 2026-12-03
- Label every repo the same way, and say plainly that gu works outside $WORK #19 https://github.com/amit-varde/env/pull/19 2026-12-03
- Make the tests gate name the check that failed, and test that gate #18 https://github.com/amit-varde/env/pull/18 2026-12-03
- Make a failing release-test check say why, not just which #17 https://github.com/amit-varde/env/pull/17 2026-12-03
- Point host-level links at the main checkout, not a temporary worktree #16 https://github.com/amit-varde/env/pull/16 2026-12-03

