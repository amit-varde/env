#!/usr/bin/env bash
# -----------------------------------------------------------------------------
# File: env/tests/test-install-files.sh
# Description: setup copies files into $HOME and links nothing into the repo
# -----------------------------------------------------------------------------
# What is proved here, against a throwaway clone of THIS working tree and a
# throwaway HOME:
#   - a fresh install leaves copies, no links into the repo, and a clean repo
#   - a copy you edited is kept; one you did not is updated; a file that left
#     the repo leaves HOME too, unless you edited it
#   - every link an older setup made (dangling ones included) becomes a copy,
#     and local.conf and plaintext hosts move to ~/.ssh/config.d
#   - a link of your own is left alone; so is an ssh config of your own, which
#     gets an Include of config.env
#   - a swap of a linked folder that was killed part way is finished
#   - env-doctor, /env-ssh and cursor-sync agree with all of the above
#   - a fresh ssh install writes hosts.conf from the template; an existing
#     hosts.conf is left alone
#
# No network and no Cursor: cursor-sync is pointed at a temporary folder.
#
# Usage: tests/test-install-files.sh
# Exit:  0 all checks passed, 1 a check failed
# -----------------------------------------------------------------------------
# shellcheck disable=SC2016,SC2034  # check conditions are evaluated by check()
set -uo pipefail

SRC_TREE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

TMP_BASE="${TMPDIR:-/tmp}"; TMP_BASE="${TMP_BASE%/}"
T="$(mktemp -d "$TMP_BASE/install-files-test.XXXXXX")" || { echo "cannot create a temp dir" >&2; exit 1; }
T="$(cd "$T" && pwd -P)"
trap 'chmod -R u+w "$T" 2>/dev/null; rm -rf "$T"' EXIT

pass=0
fail=0
check() {
  if eval "$2"; then echo "  ok   $1"; pass=$((pass + 1))
  else echo "  FAIL $1"; fail=$((fail + 1)); fi
}
contains() { case "$1" in *"$2"*) return 0 ;; esac; return 1; }
mode_of() { stat -c '%a' "$1" 2>/dev/null || stat -f '%Lp' "$1"; }
real() { [ -f "$1" ] && [ ! -L "$1" ]; }
real_dir() { [ -d "$1" ] && [ ! -L "$1" ]; }
same() { real "$2" && cmp -s "$1" "$2"; }
# Links under HOME that point into the clone.
repo_links() {
  find "$HOME" -type l 2>/dev/null | while IFS= read -r l; do
    case "$(readlink "$l")" in "$REPO"/*) printf '%s\n' "$l" ;; esac
  done
}
repo_clean() { [ -z "$(git -C "$REPO" status --porcelain)" ]; }

REPO="$T/repo"
build_repo() {
  rm -rf "$REPO"; mkdir -p "$REPO"
  cp -R "$SRC_TREE/." "$REPO/" || return 1
  rm -rf "$REPO/.git" "$REPO/.claude"
  git -C "$REPO" init -q && git -C "$REPO" add -A \
    && git -C "$REPO" -c user.name=t -c user.email=t@t -c commit.gpgsign=false commit -q -m tree
}
commit_repo() {
  git -C "$REPO" add -A && git -C "$REPO" -c user.name=t -c user.email=t@t -c commit.gpgsign=false commit -q -m change
}
build_repo >/dev/null 2>&1 || { echo "could not build a repo to test" >&2; exit 1; }

unset ENV_DIR ENV_SSH_ENV_DIR ENV_SSH_SSH_HOME ENV_STATE_FILE XDG_CONFIG_HOME
# HAVE_TTY=0: run from a terminal, no tool here may stop to ask.
export BU="$REPO" USER=tester SHELL=/bin/zsh HAVE_TTY=0
export SETUP_ENV_LOG="$T/setup-env.log" SETUP_ENV_MANIFEST="$T/setup-env.manifest"
new_home() { export HOME="$T/$1"; rm -rf "$HOME"; mkdir -p "$HOME"; STATE="$HOME/.config/env/installed.tsv"; }
setup() { bash "$REPO/setup-env.sh" -y --only "${1:-dotfiles,ssh,claude}" </dev/null 2>&1; }

# ---- A fresh machine -----------------------------------------------------------
echo "a fresh install"
new_home fresh
out="$(setup)"; rc=$?
check "setup-env.sh exits 0" '[ "$rc" -eq 0 ]'
check "~/.ssh/config is a copy, mode 600" 'same "$REPO/skel/ssh/config" "$HOME/.ssh/config" && [ "$(mode_of "$HOME/.ssh/config")" = 600 ]'
check "~/.ssh/config.d is a folder of its own" 'real_dir "$HOME/.ssh/config.d"'
check "local.conf is written there" 'grep -q "User tester" "$HOME/.ssh/config.d/local.conf"'
check "hosts.conf is seeded from the template, mode 600" 'same "$REPO/skel/ssh/config.d/hosts.conf.template" "$HOME/.ssh/config.d/hosts.conf" && [ "$(mode_of "$HOME/.ssh/config.d/hosts.conf")" = 600 ]'
check "perms.sh is a copy, mode 700" 'same "$REPO/skel/ssh/perms.sh" "$HOME/.ssh/perms.sh" && [ "$(mode_of "$HOME/.ssh/perms.sh")" = 700 ]'
check "Claude settings are a copy" 'same "$REPO/skel/claude/settings.json" "$HOME/.claude/settings.json"'
check "the env-ssh skill is a copy" 'real_dir "$HOME/.claude/skills/env-ssh" && same "$REPO/skel/claude/skills/env-ssh/SKILL.md" "$HOME/.claude/skills/env-ssh/SKILL.md"'
check "with its script" 'same "$REPO/skel/claude/skills/env-ssh/scripts/env-ssh.sh" "$HOME/.claude/skills/env-ssh/scripts/env-ssh.sh"'
check "the routing rule stays off under -y" '[ ! -e "$HOME/.claude/rules/model-routing.md" ]'
check "vimrc is not installed under -y" '[ ! -e "$HOME/.vimrc" ]'
check "rc files are installed" 'real "$HOME/.zshrc" && real "$HOME/.bashrc" && real "$HOME/.cshrc"'
check "the aliases are a copy, not under a name tcsh loads" 'same "$REPO/skel/dotfiles/alias" "$HOME/.config/env/aliases" && [ ! -e "$HOME/.alias" ]'
check "nothing in HOME links into the repo" '[ -z "$(repo_links)" ]'
check "the repo is untouched" 'repo_clean'
check "what was installed is recorded" 'grep -q "$HOME/.claude/settings.json" "$STATE"'
check "no temporary files are left" '[ -z "$(find "$HOME" -name ".env-install.*")" ]'

echo "a second run changes nothing"
before="$(cat "$STATE")"
out="$(setup)"; rc=$?
check "exits 0" '[ "$rc" -eq 0 ]'
check "copies are reported up to date" 'contains "$out" "$HOME/.ssh/config is up to date"'
printf '# mine\n' >> "$HOME/.bashrc"
out="$(setup)"
check "a kept rc file says where your settings go" 'contains "$out" "Machine-specific settings belong in ~/.bashrc.local"'
check "the record is unchanged but for rc files" '[ "$(printf "%s\n" "$before" | grep -v rc)" = "$(grep -v rc "$STATE")" ]'
check "no backups of the copies" '[ -z "$(find "$HOME/.claude" "$HOME/.ssh" -name "*.bak-*")" ]'

echo "your edits are kept, the repo's changes arrive"
echo '{ "mine": true }' > "$HOME/.claude/settings.json"
echo "# my alias edit" >> "$HOME/.config/env/aliases"
echo "# newer" >> "$REPO/skel/claude/skills/env-ssh/SKILL.md"
echo "# newer" >> "$REPO/skel/ssh/config"
commit_repo >/dev/null
doctor="$(bash "$REPO/bin/env-doctor" 2>&1)"
check "env-doctor: an older copy is named" 'contains "$doctor" "~/.ssh/config is older than the repo"'
check "env-doctor: an older skill is named" 'contains "$doctor" "older than the repo'"'"'s: env-ssh"'
check "env-doctor: an edited file is yours, not a warning" 'printf "%s\n" "$doctor" | grep -q "ok.*settings.json is your own"'
out="$(setup)"
check "the edited settings.json is kept" 'grep -q mine "$HOME/.claude/settings.json"'
check "the edited aliases are kept" 'grep -q "my alias edit" "$HOME/.config/env/aliases"'
check "and the run says so" 'contains "$out" "$HOME/.claude/settings.json left alone"'
check "the unedited skill is updated" 'same "$REPO/skel/claude/skills/env-ssh/SKILL.md" "$HOME/.claude/skills/env-ssh/SKILL.md"'
check "the unedited ssh config is updated" 'same "$REPO/skel/ssh/config" "$HOME/.ssh/config"'

echo "a file that left the repo"
echo gone > "$REPO/skel/claude/skills/env-ssh/gone.md"; echo kept > "$REPO/skel/claude/skills/env-ssh/kept.md"
commit_repo >/dev/null; setup claude >/dev/null
echo "my edit" >> "$HOME/.claude/skills/env-ssh/kept.md"
rm "$REPO/skel/claude/skills/env-ssh/gone.md" "$REPO/skel/claude/skills/env-ssh/kept.md"; commit_repo >/dev/null
out="$(setup claude)"
check "the unedited copy is removed" '[ ! -e "$HOME/.claude/skills/env-ssh/gone.md" ]'
check "the edited copy is kept, and the run says so" '[ -f "$HOME/.claude/skills/env-ssh/kept.md" ] && contains "$out" "kept, because you changed it"'

echo "a record from before skel/ names the same file"
new_home records
setup claude >/dev/null
awk -F'\t' -v OFS='\t' '{ sub(/\/skel\/claude\//, "/claude/", $3); print }' "$STATE" > "$STATE.old" && mv "$STATE.old" "$STATE"
check "the record now names the old path" 'grep -q "$REPO/claude/settings.json" "$STATE"'
echo "# after the move" >> "$REPO/skel/claude/skills/env-ssh/SKILL.md"; commit_repo >/dev/null
out="$(setup claude)"
check "an unedited copy is updated, not called another repo's" 'same "$REPO/skel/claude/skills/env-ssh/SKILL.md" "$HOME/.claude/skills/env-ssh/SKILL.md" && ! contains "$out" "from another repo"'
check "and the record names the new path" 'grep -q "$REPO/skel/claude/skills/env-ssh/SKILL.md" "$STATE" && ! grep -q "$REPO/claude/" "$STATE"'

# ---- A machine with the old layout ---------------------------------------------
echo "links from an older setup become copies"
build_repo >/dev/null 2>&1
new_home old
mkdir -p "$HOME/.ssh" "$HOME/.claude/skills" "$HOME/.claude/rules"
# After a pull the tracked files are under skel/, so the links below dangle, and
# your own files are still where they were.
mkdir -p "$REPO/ssh/config.d"
printf 'Host *\n    User old-me\n' > "$REPO/ssh/config.d/local.conf"; chmod 600 "$REPO/ssh/config.d/local.conf"
printf 'Host box\n    HostName box\n' > "$REPO/ssh/config.d/hosts.conf"
ln -s "$REPO/ssh/config" "$HOME/.ssh/config"
ln -s "$REPO/ssh/config.d" "$HOME/.ssh/config.d"
ln -s "$REPO/.ssh/perms.sh" "$HOME/.ssh/perms.sh"
ln -s "/gone/env/claude/settings.json" "$HOME/.claude/settings.json"   # a checkout that moved
ln -s "$REPO/claude/skills/env-ssh" "$HOME/.claude/skills/env-ssh"
ln -s "$REPO/claude/skills/gu-push" "$HOME/.claude/skills/gu-push"    # a retired skill
ln -s "$REPO/claude/rules-available/model-routing.md" "$HOME/.claude/rules/model-routing.md"
ln -s "$REPO/dotfiles/vimrc" "$HOME/.vimrc"
echo "set nu" > "$T/theirs.vim"
out="$(setup)"; rc=$?
check "exits 0" '[ "$rc" -eq 0 ]'
check "no link into the repo is left" '[ -z "$(repo_links)" ]'
check "~/.ssh/config is a copy" 'same "$REPO/skel/ssh/config" "$HOME/.ssh/config"'
check "config.d is a real folder" 'real_dir "$HOME/.ssh/config.d"'
check "local.conf moved with its content and mode" 'grep -q old-me "$HOME/.ssh/config.d/local.conf" && [ "$(mode_of "$HOME/.ssh/config.d/local.conf")" = 600 ]'
check "plaintext hosts moved too" 'grep -q "HostName box" "$HOME/.ssh/config.d/hosts.conf"'
check "the originals are left in the checkout, and named" '[ -f "$REPO/ssh/config.d/hosts.conf" ] && contains "$out" "No longer read"'
check "the dangling settings link is replaced" 'same "$REPO/skel/claude/settings.json" "$HOME/.claude/settings.json"'
check "the skill link is replaced" 'real_dir "$HOME/.claude/skills/env-ssh" && real "$HOME/.claude/skills/env-ssh/SKILL.md"'
check "the retired skill link is gone" '[ ! -L "$HOME/.claude/skills/gu-push" ]'
check "a rule that was on stays on, as a copy" 'same "$REPO/skel/claude/rules-available/model-routing.md" "$HOME/.claude/rules/model-routing.md"'
check "vimrc is a copy" 'same "$REPO/skel/dotfiles/vimrc" "$HOME/.vimrc"'
check "tracked files in the repo are untouched" 'repo_clean'

echo "links of your own are left alone"
new_home foreign
mkdir -p "$HOME/.ssh" "$HOME/.claude" "$T/mine/config.d"
printf 'Host mine\n' > "$T/mine/config"; echo '{}' > "$T/mine/settings.json"
ln -s "$T/mine/config" "$HOME/.ssh/config"
ln -s "$T/mine/config.d" "$HOME/.ssh/config.d"
ln -s "$T/mine/settings.json" "$HOME/.claude/settings.json"
out="$(setup)"; rc=$?
check "exits 0" '[ "$rc" -eq 0 ]'
check "the ssh links stay" '[ "$(readlink "$HOME/.ssh/config")" = "$T/mine/config" ] && [ "$(readlink "$HOME/.ssh/config.d")" = "$T/mine/config.d" ]'
check "what they point at is not written to" '[ "$(cat "$T/mine/config")" = "Host mine" ] && [ "$(cat "$T/mine/settings.json")" = "{}" ]'
check "env's config is beside it, to Include" 'same "$REPO/skel/ssh/config" "$HOME/.ssh/config.env"'
check "the run warns" 'contains "$out" "not into env; left alone"'

echo "an ssh config of your own"
new_home own
mkdir -p "$HOME/.ssh"
printf 'Host mine\n    HostName mine\n' > "$HOME/.ssh/config"
setup ssh >/dev/null
check "it gets an Include of config.env at the top" '[ "$(head -1 "$HOME/.ssh/config")" = "Include config.env" ] && grep -q "Host mine" "$HOME/.ssh/config"'
check "with a backup of what was there" 'ls "$HOME"/.ssh/config.bak-* >/dev/null 2>&1'
check "config.env is a copy" 'same "$REPO/skel/ssh/config" "$HOME/.ssh/config.env"'
setup ssh >/dev/null
check "a re-run adds it once" '[ "$(grep -c "Include config.env" "$HOME/.ssh/config")" = 1 ]'
new_home oldinclude
mkdir -p "$HOME/.ssh"
printf 'Include %s/ssh/config\n\nHost mine\n' "$REPO" > "$HOME/.ssh/config"
setup ssh >/dev/null
check "an Include of the checkout is re-pointed" '[ "$(head -1 "$HOME/.ssh/config")" = "Include config.env" ] && ! grep -q "$REPO" "$HOME/.ssh/config"'

echo "a swap killed part way"
new_home killed
mkdir -p "$HOME/.ssh/config.d.env-ready"
echo "# verified copy" > "$HOME/.ssh/config.d.env-ready/local.conf"
ln -s "$REPO/ssh/config.d" "$HOME/.ssh/config.d"
setup ssh >/dev/null
check "is finished by the next run" 'real_dir "$HOME/.ssh/config.d" && grep -q "verified copy" "$HOME/.ssh/config.d/local.conf"'
new_home halfway
mkdir -p "$HOME/.ssh/config.d.env-staging"
echo partial > "$HOME/.ssh/config.d.env-staging/junk"
ln -s "$REPO/ssh/config.d" "$HOME/.ssh/config.d"
setup ssh >/dev/null
check "a half-made copy is thrown away and redone" 'real_dir "$HOME/.ssh/config.d" && [ ! -e "$HOME/.ssh/config.d/junk" ] && [ ! -e "$HOME/.ssh/config.d.env-staging" ]'

echo "~/.claude linked to the repo's claude/"
build_repo >/dev/null 2>&1
new_home claudehome
mkdir -p "$REPO/claude/projects"; echo session > "$REPO/claude/projects/one"
ln -s "$REPO/claude" "$HOME/.claude"
out="$(setup claude)"
check "-y leaves it, and says so" '[ -L "$HOME/.claude" ] && contains "$out" "still links into the repo"'
check "nothing is written through it" 'repo_clean'
out="$(bash -c '
  source "$BU/lib/common.bash" >/dev/null 2>&1
  ENV_DIR="$BU"; ENV_LINK_DIR="$BU"; ASSUME_YES=1; HAVE_TTY=0; STAMP=test
  confirm() { return 0; }
  do_claude
' 2>&1)"
check "on a yes it becomes a folder" 'real_dir "$HOME/.claude"'
check "with your own files in it" '[ "$(cat "$HOME/.claude/projects/one")" = session ]'
check "and the repo's left where they were" '[ -f "$REPO/claude/projects/one" ] && repo_clean'

# ---- The tools that share the engine -------------------------------------------
echo "/env-ssh from the installed copy"
build_repo >/dev/null 2>&1
new_home envssh
mkdir -p "$HOME/.ssh"
setup claude >/dev/null
S="$HOME/.claude/skills/env-ssh/scripts/env-ssh.sh"
out="$(env -u BU bash "$S" paths 2>&1)"
check "it finds the repo setup copied it from" 'contains "$out" "ENV_DIR   $REPO"'
out="$(env -u BU bash "$S" install-config 2>&1)"; rc=$?
check "install-config is a dry run" '[ "$rc" -eq 0 ] && [ ! -e "$HOME/.ssh/config" ] && [ ! -e "$HOME/.ssh/config.d" ]'
check "and does not say it installed anything" 'contains "$out" "would copy" && ! contains "$out" "Installed"'
out="$(env -u BU bash "$S" link-config --apply 2>&1)"; rc=$?
check "the old name link-config still works" '[ "$rc" -eq 0 ] && same "$REPO/skel/ssh/config" "$HOME/.ssh/config"'
echo "# mine" >> "$HOME/.ssh/config"
env -u BU bash "$S" install-config --apply >/dev/null 2>&1
check "an edited config is kept" 'grep -q "# mine" "$HOME/.ssh/config"'
out="$(env -u BU bash "$S" status 2>&1)"
check "status says it was edited" 'contains "$out" "edited here"'
env -u BU bash "$S" install-config --force --apply >/dev/null 2>&1
check "--force replaces it, keeping a backup" 'same "$REPO/skel/ssh/config" "$HOME/.ssh/config" && ls "$HOME"/.ssh/config.bak-* >/dev/null 2>&1'

echo "cursor-sync copies"
new_home cursor
export CURSOR_USER_DIR="$T/cursor/User"; mkdir -p "$CURSOR_USER_DIR"
ln -s "$REPO/cursor/settings.json" "$CURSOR_USER_DIR/settings.json"
cs() { bash "$REPO/bin/cursor-sync" "$@" --no-extensions </dev/null 2>&1; }
out="$(cs status)"
check "status names the old link" 'contains "$out" "linked to the repo (old layout)"'
cs apply >/dev/null; rc=$?
check "apply turns it into a copy" 'same "$REPO/skel/cursor/settings.json" "$CURSOR_USER_DIR/settings.json"'
echo '// repo change' >> "$REPO/skel/cursor/settings.json"; commit_repo >/dev/null
check "an older copy is reported" 'contains "$(cs status)" "older than the repo"'
cs apply >/dev/null
check "and updated without asking" 'same "$REPO/skel/cursor/settings.json" "$CURSOR_USER_DIR/settings.json"'
echo '// my change' >> "$CURSOR_USER_DIR/settings.json"
out="$(cs apply)"; rc=$?
check "your change is kept" '[ "$rc" -eq 1 ] && grep -q "my change" "$CURSOR_USER_DIR/settings.json"'
cs export >/dev/null
check "export brings it into the repo" 'grep -q "my change" "$REPO/skel/cursor/settings.json"'
unset CURSOR_USER_DIR

echo "an existing hosts.conf is left alone"
new_home keep-hosts
mkdir -p "$HOME/.ssh/config.d"
printf 'Host mine\n    HostName mine.example\n' > "$HOME/.ssh/config.d/hosts.conf"
setup ssh >/dev/null
check "setup does not replace it" 'grep -q "HostName mine.example" "$HOME/.ssh/config.d/hosts.conf"'
check "and does not write the template over it" '! same "$REPO/skel/ssh/config.d/hosts.conf.template" "$HOME/.ssh/config.d/hosts.conf"'

echo "setup's own block in an rc file is not your edit, and survives a replace"
new_home block
setup dotfiles >/dev/null
setup shell >/dev/null
rc="$HOME/.zshrc"
env_line() { grep -c '^\[ -f .*/env\.sh' "$1"; }
check "the shell step wired the rc file" '[ "$(env_line "$rc")" = 1 ]'
out="$(setup dotfiles)"
check "a block-only difference counts as up to date" 'contains "$out" "$rc is up to date"'
check "and keeps the block" '[ "$(env_line "$rc")" = 1 ]'
sed 's/^ENV_AUTOLOAD=1$/ENV_AUTOLOAD=0/' "$rc" > "$rc.new" && mv "$rc.new" "$rc"
echo "# newer" >> "$REPO/skel/dotfiles/zshrc"; commit_repo >/dev/null
out="$(setup dotfiles)"
check "the repo's change arrives without a question" 'grep -qx "# newer" "$rc" && ! contains "$out" "$rc differs"'
check "with the block and your ENV_AUTOLOAD value" '[ "$(env_line "$rc")" = 1 ] && grep -qx "ENV_AUTOLOAD=0" "$rc"'
echo "# my line" >> "$rc"
out="$(printf 'y\n' | HAVE_TTY=1 bash -c 'source "$BU/lib/common.bash"; source "$BU/lib/install-files.bash"; ENV_DIR="$BU"; confirm() { return 0; }; install_file "$BU/skel/dotfiles/zshrc" "$HOME/.zshrc" 644 offer' 2>&1)"
check "replacing an edited rc file drops your line" '! grep -qx "# my line" "$rc"'
check "but keeps setup's block" '[ "$(env_line "$rc")" = 1 ] && grep -qx "ENV_AUTOLOAD=0" "$rc"'
# What an older setup leaves after its dotfile block is removed.
printf '\n' >> "$HOME/.bashrc"
out="$(setup dotfiles)"
check "a left-over blank line is not an edit" 'contains "$out" "$HOME/.bashrc is up to date"'

echo
echo "passed $pass, failed $fail"
[ "$fail" -eq 0 ]
