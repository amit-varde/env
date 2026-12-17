#!/usr/bin/env bash
# -----------------------------------------------------------------------------
# File: env/tests/test-claude-skill-links.sh
# Description: setup-env.sh links skills AND their helper kits into
#              ~/.claude/skills, at the repo's MAIN worktree, and env-doctor
#              reports a missing helper link or one into a temporary worktree.
# -----------------------------------------------------------------------------
# A helper kit has no SKILL.md (it has a CONVENTIONS.md or a bin/), and skills
# run it by path, so a loop that linked only SKILL.md folders left it out. The
# repo has no helper kit of its own, so this runs on a copy of the working tree
# with a kit and two skills added. Throwaway HOME, ~/.claude a real folder.
#
# The second half covers the worktree case. This repo's own flow works in
# <repo>/.claude/worktrees/<name> and `gu worktree --cleanup` deletes those once
# their PR merges, so a run from inside one used to leave every ~/.claude link
# pointing at a checkout that was about to be removed. The links must name the
# main checkout instead, and env-doctor must FAIL on a machine that already has
# the broken ones.
#
# Usage: tests/test-claude-skill-links.sh
# Exit:  0 all checks passed, 1 a check failed
# -----------------------------------------------------------------------------
# shellcheck disable=SC2034  # variables are read by the check conditions, which check() evals
set -uo pipefail

SRC="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

TMP_BASE="${TMPDIR:-/tmp}"; TMP_BASE="${TMP_BASE%/}"
T="$(mktemp -d "$TMP_BASE/skill-links-test.XXXXXX")" || { echo "cannot create a temp dir" >&2; exit 1; }
trap 'rm -rf "$T"' EXIT
export HOME="$T/home" SETUP_ENV_LOG="$T/setup-env.log" SETUP_ENV_MANIFEST="$T/setup-env.manifest"
mkdir -p "$HOME/.claude"
SK="$HOME/.claude/skills"

# The repo under test: this working tree, uncommitted changes included, plus the
# fixture kit and skills. A git repo, so a worktree can be added further down.
# Its .git and .claude are left behind, so nothing of this machine comes along.
CLONE="$T/clone"
mkdir -p "$CLONE"
build_repo() {
  cp -R "$SRC/." "$CLONE/" || return 1
  rm -rf "$CLONE/.git" "$CLONE/.claude" || return 1
  local s
  mkdir -p "$CLONE/claude/skills/kit-common/bin" || return 1
  echo "# conventions" > "$CLONE/claude/skills/kit-common/CONVENTIONS.md"
  printf '#!/bin/sh\necho kit\n' > "$CLONE/claude/skills/kit-common/bin/kit"
  for s in kit-push kit-auth; do
    mkdir -p "$CLONE/claude/skills/$s" || return 1
    printf -- '---\nname: %s\ndescription: fixture\n---\n' "$s" > "$CLONE/claude/skills/$s/SKILL.md"
  done
  git -C "$CLONE" init -q || return 1
  git -C "$CLONE" add -A || return 1
  git -C "$CLONE" -c user.name=t -c user.email=t@t -c commit.gpgsign=false \
      commit -q -m "working tree under test"
}
build_repo >/dev/null 2>&1 || { echo "  FAIL could not build the repo under test"; exit 1; }
CLONE="$(cd -P "$CLONE" && pwd -P)"
REPO="$CLONE"
MAIN="$CLONE"
export BU="$REPO"     # pin the checkout under test (env.sh exports BU into shells)

pass=0
fail=0
check() {
  if eval "$2"; then echo "  ok   $1"; pass=$((pass + 1))
  else echo "  FAIL $1"; fail=$((fail + 1)); fi
}
contains() { case "$1" in *"$2"*) return 0 ;; esac; return 1; }
phys() { ( cd -P "$1" 2>/dev/null && pwd -P ); }

echo "setup-env.sh --only claude (per-skill links)"
out="$(bash "$REPO/setup-env.sh" -y --only claude </dev/null 2>&1)"; rc=$?
check "setup-env.sh exits 0" '[ "$rc" -eq 0 ]'
check "kit-common is linked to the main checkout's folder" '[ -L "$SK/kit-common" ] && [ "$(phys "$SK/kit-common")" = "$(phys "$MAIN/claude/skills/kit-common")" ]'
check "the path the skills call exists" '[ -f "$SK/kit-common/bin/kit" ] && [ -f "$SK/kit-common/CONVENTIONS.md" ]'
check "~/.claude/skills/kit-common/bin/kit runs" 'sh "$SK/kit-common/bin/kit" >/dev/null 2>&1'
missing=""
for d in "$MAIN"/claude/skills/*/; do
  d="${d%/}"; [ -f "$d/SKILL.md" ] || continue
  [ -f "$SK/$(basename "$d")/SKILL.md" ] || missing="$missing $(basename "$d")"
done
check "every SKILL.md folder is linked (missing:${missing:- none})" '[ -z "$missing" ]'
# synced/ and other app folders (no SKILL.md, no CONVENTIONS.md, no bin/) stay out.
mkdir -p "$T/synced/some-skill"
kind_of() { BU="$REPO" bash -c 'source "$BU/lib/common.bash"; claude_skill_kind "$1"' _ "$1"; }
check "claude_skill_kind: SKILL.md folder is a skill" '[ "$(kind_of "$REPO/claude/skills/kit-push")" = skill ]'
check "claude_skill_kind: kit-common is a helper" '[ "$(kind_of "$REPO/claude/skills/kit-common")" = helper ]'
check "claude_skill_kind: an app folder like synced/ is neither" '[ -z "$(kind_of "$T/synced")" ]'

echo "env-doctor"
out="$(bash "$REPO/bin/env-doctor" 2>&1)"
check "reports kit-common as reachable" 'contains "$out" "skill helper kit-common reachable"'
check "no FAIL in the Claude section" '! printf "%s\n" "$out" | sed -n "/Claude Code settings and skills/,/^$/p" | grep -q FAIL'

rm "$SK/kit-common"
out="$(bash "$REPO/bin/env-doctor" 2>&1)"; rc=$?
check "missing kit-common link is a FAIL with the fix" 'printf "%s\n" "$out" | grep -q "FAIL.*skill helper kit-common not linked.*setup-env.sh --only claude"'
check "env-doctor exits 1 (FAIL)" '[ "$rc" -eq 1 ]'

out="$(bash "$REPO/setup-env.sh" -y --only claude </dev/null 2>&1)"
check "setup-env.sh puts the link back" '[ -L "$SK/kit-common" ] && [ -f "$SK/kit-common/bin/kit" ]'

echo "backups (link_to)"
# Re-pointing a skill link must not leave <name>.bak-* in skills/ (Claude loads it
# as a second copy of the skill), and a real folder must be moved, not lost.
ln -sfn "$T" "$SK/kit-push"                         # a link to somewhere else
rm -f "$SK/kit-auth"; mkdir "$SK/kit-auth"
echo keep > "$SK/kit-auth/SKILL.md"                 # a real folder (a stale copy)
out="$(bash "$REPO/setup-env.sh" -y --only claude </dev/null 2>&1)"
check "re-pointed link goes to the repo again" '[ "$(phys "$SK/kit-push")" = "$(phys "$MAIN/claude/skills/kit-push")" ]'
check "nothing named *.bak-* is left in ~/.claude/skills" '[ -z "$(ls "$SK" | grep "\.bak-")" ]'
check "the re-point is in the change log with the old target" 'grep -q "RELINK $SK/kit-push -> .* (was -> $T)" "$SETUP_ENV_LOG"'
check "a real skill folder is moved to ~/.claude/skills-backup, contents kept" 'grep -qx keep "$HOME"/.claude/skills-backup/kit-auth.bak-*/SKILL.md'
check "and kit-auth is then the repo's link" '[ -L "$SK/kit-auth" ] && [ -f "$SK/kit-auth/SKILL.md" ]'
ln -s "$MAIN/claude/skills/kit-push" "$SK/kit-push.bak-20000101-000000"
out="$(bash "$REPO/bin/env-doctor" 2>&1)"
check "env-doctor warns about a leftover *.bak-* in skills/" 'contains "$out" "backup(s) named *.bak-* in ~/.claude/skills"'

# ---- A run from inside a linked worktree ------------------------------------
# A worktree of the repo under test, and a second throwaway HOME.
echo "setup-env.sh from inside a linked worktree"
WT="$CLONE/.claude/worktrees/wt-test"
H2="$T/home2"
mkdir -p "$H2/.claude"
SK2="$H2/.claude/skills"
CLONE_P=""             # git prints paths with the symlinks resolved ($TMPDIR has them)
if ! git -C "$CLONE" worktree add -q -b wt-test "$WT" HEAD >/dev/null 2>&1; then
  echo "  FAIL could not add a worktree to test"; fail=$((fail + 1))
else
  out="$(HOME="$H2" BU="$WT" SETUP_ENV_LOG="$T/setup-env-wt.log" \
         SETUP_ENV_MANIFEST="$T/manifest-wt" \
         bash "$WT/setup-env.sh" -y --only claude </dev/null 2>&1)"; rc=$?
  check "setup-env.sh exits 0 from the worktree" '[ "$rc" -eq 0 ]'
  CLONE_P="$(phys "$CLONE")"
  check "it says links will point at the main checkout" 'contains "$out" "main checkout $CLONE_P"'
  check "kit-common is linked to the MAIN checkout, not the worktree" \
    '[ "$(phys "$SK2/kit-common")" = "$(phys "$CLONE/claude/skills/kit-common")" ]'
  check "no ~/.claude link points into the worktree" \
    '[ -z "$(find "$SK2" -maxdepth 1 -type l -lname "$WT/*" 2>/dev/null)" ]'
  check "the change log records both paths" \
    'grep -q "SETUP start: repo=$WT links=$CLONE_P" "$T/setup-env-wt.log"'

  # The failure this guards: the worktree goes, every link into it dangles, and
  # a path the skills run by absolute path is the first to break.
  git -C "$CLONE" worktree remove --force "$WT" 2>/dev/null
  check "the worktree is really gone" '[ ! -d "$WT" ]'
  check "the path the skills call still works" \
    'sh "$SK2/kit-common/bin/kit" >/dev/null 2>&1'

  echo "env-doctor on a machine linked from a worktree"
  ln -sfn "$WT/claude/skills/kit-common" "$SK2/kit-common"
  out="$(HOME="$H2" BU="$CLONE" bash "$CLONE/bin/env-doctor" 2>&1)"; rc=$?
  check "a link into a worktree is a FAIL with the fix" \
    'printf "%s\n" "$out" | grep -q "FAIL.*temporary git worktree.*setup-env.sh --only claude"'
  check "env-doctor exits 1 on it" '[ "$rc" -eq 1 ]'
  out="$(HOME="$H2" BU="$CLONE" bash "$CLONE/setup-env.sh" -y --only claude </dev/null 2>&1)"
  check "setup-env.sh re-points it at the main checkout" \
    '[ "$(phys "$SK2/kit-common")" = "$(phys "$CLONE/claude/skills/kit-common")" ]'
  out="$(HOME="$H2" BU="$CLONE" bash "$CLONE/bin/env-doctor" 2>&1)"
  check "env-doctor then reports no worktree link" \
    'contains "$out" "no ~/.claude link points into a temporary git worktree"'
fi

echo
echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]
