#!/usr/bin/env bash
# -----------------------------------------------------------------------------
# File: env/tests/test-claude-skill-links.sh
# Description: setup-env.sh copies skills AND their helper kits into
#              ~/.claude/skills, links nothing, keeps what is yours, and
#              env-doctor reports a helper kit that is missing.
# -----------------------------------------------------------------------------
# A helper kit has no SKILL.md (it has a CONVENTIONS.md or a bin/), and skills
# run it by path, so a loop that took only SKILL.md folders would leave it out.
# The repo has no helper kit of its own, so this runs on a copy of the working
# tree with a kit and two skills added. Throwaway HOME, ~/.claude a real folder.
#
# The second half covers a run from <repo>/.claude/worktrees/<name>, which `gu
# worktree --cleanup` deletes once its PR merges: what such a run installs must
# keep working afterwards.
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
  mkdir -p "$CLONE/skel/claude/skills/kit-common/bin" || return 1
  echo "# conventions" > "$CLONE/skel/claude/skills/kit-common/CONVENTIONS.md"
  printf '#!/bin/sh\necho kit\n' > "$CLONE/skel/claude/skills/kit-common/bin/kit"
  for s in kit-push kit-auth; do
    mkdir -p "$CLONE/skel/claude/skills/$s" || return 1
    printf -- '---\nname: %s\ndescription: fixture\n---\n' "$s" > "$CLONE/skel/claude/skills/$s/SKILL.md"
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

echo "setup-env.sh --only claude (copies)"
out="$(bash "$REPO/setup-env.sh" -y --only claude </dev/null 2>&1)"; rc=$?
check "setup-env.sh exits 0" '[ "$rc" -eq 0 ]'
check "kit-common is a real folder, not a link" '[ -d "$SK/kit-common" ] && [ ! -L "$SK/kit-common" ]'
check "the path the skills call exists" '[ -f "$SK/kit-common/bin/kit" ] && [ -f "$SK/kit-common/CONVENTIONS.md" ]'
check "~/.claude/skills/kit-common/bin/kit runs" 'sh "$SK/kit-common/bin/kit" >/dev/null 2>&1'
missing=""
for d in "$MAIN"/skel/claude/skills/*/; do
  d="${d%/}"; [ -f "$d/SKILL.md" ] || continue
  [ -f "$SK/$(basename "$d")/SKILL.md" ] || missing="$missing $(basename "$d")"
done
check "every SKILL.md folder is copied (missing:${missing:- none})" '[ -z "$missing" ]'
check "nothing under ~/.claude/skills is a link" '[ -z "$(find "$SK" -type l)" ]'
# synced/ and other app folders (no SKILL.md, no CONVENTIONS.md, no bin/) stay out.
mkdir -p "$T/synced/some-skill"
kind_of() { BU="$REPO" bash -c 'source "$BU/lib/common.bash"; claude_skill_kind "$1"' _ "$1"; }
check "claude_skill_kind: SKILL.md folder is a skill" '[ "$(kind_of "$REPO/skel/claude/skills/kit-push")" = skill ]'
check "claude_skill_kind: kit-common is a helper" '[ "$(kind_of "$REPO/skel/claude/skills/kit-common")" = helper ]'
check "claude_skill_kind: an app folder like synced/ is neither" '[ -z "$(kind_of "$T/synced")" ]'

echo "env-doctor"
out="$(bash "$REPO/bin/env-doctor" 2>&1)"
check "reports kit-common as reachable" 'contains "$out" "skill helper kit-common reachable"'
check "no FAIL in the Claude section" '! printf "%s\n" "$out" | sed -n "/Claude Code settings and skills/,/^$/p" | grep -q FAIL'

rm -r "$SK/kit-common"
out="$(bash "$REPO/bin/env-doctor" 2>&1)"; rc=$?
check "a missing kit-common is a FAIL with the fix" 'printf "%s\n" "$out" | grep -q "FAIL.*skill helper kit-common not installed.*setup-env.sh --only claude"'
check "env-doctor exits 1 (FAIL)" '[ "$rc" -eq 1 ]'

out="$(bash "$REPO/setup-env.sh" -y --only claude </dev/null 2>&1)"
check "setup-env.sh puts the kit back" '[ -f "$SK/kit-common/bin/kit" ]'

echo "what is yours is left alone"
rm -r "$SK/kit-push"; ln -s "$T/synced" "$SK/kit-push"     # your own link
echo mine > "$SK/kit-auth/SKILL.md"                        # your own edit
ln -s "$MAIN/claude/skills/gu-gone" "$SK/gu-gone"          # a skill the repo no longer has
out="$(bash "$REPO/setup-env.sh" -y --only claude </dev/null 2>&1)"
check "your own link stays" '[ "$(readlink "$SK/kit-push")" = "$T/synced" ]'
check "your edit stays" '[ "$(cat "$SK/kit-auth/SKILL.md")" = mine ]'
check "the dead link to a retired skill is removed" '[ ! -L "$SK/gu-gone" ]'
check "nothing named *.bak-* is left in ~/.claude/skills" '[ -z "$(ls "$SK" | grep "\.bak-")" ]'
mkdir "$SK/kit-push.bak-20000101-000000"
out="$(bash "$REPO/bin/env-doctor" 2>&1)"
check "env-doctor warns about a leftover *.bak-* in skills/" 'contains "$out" "backup(s) named *.bak-* in ~/.claude/skills"'

# ---- A run from inside a linked worktree ------------------------------------
# A worktree of the repo under test, and a second throwaway HOME.
echo "setup-env.sh from inside a linked worktree"
WT="$CLONE/.claude/worktrees/wt-test"
H2="$T/home2"
mkdir -p "$H2/.claude"
SK2="$H2/.claude/skills"
if ! git -C "$CLONE" worktree add -q -b wt-test "$WT" HEAD >/dev/null 2>&1; then
  echo "  FAIL could not add a worktree to test"; fail=$((fail + 1))
else
  out="$(HOME="$H2" BU="$WT" SETUP_ENV_LOG="$T/setup-env-wt.log" \
         SETUP_ENV_MANIFEST="$T/manifest-wt" \
         bash "$WT/setup-env.sh" -y --only claude </dev/null 2>&1)"; rc=$?
  check "setup-env.sh exits 0 from the worktree" '[ "$rc" -eq 0 ]'
  check "it makes no link at all" '[ -z "$(find "$H2/.claude" -type l)" ]'
  git -C "$CLONE" worktree remove --force "$WT" 2>/dev/null
  check "the worktree is really gone" '[ ! -d "$WT" ]'
  check "the path the skills call still works" 'sh "$SK2/kit-common/bin/kit" >/dev/null 2>&1'

  echo "env-doctor on a machine an older setup linked from a worktree"
  rm -r "$SK2/kit-common"
  ln -s "$WT/claude/skills/kit-common" "$SK2/kit-common"
  out="$(HOME="$H2" BU="$CLONE" bash "$CLONE/bin/env-doctor" 2>&1)"; rc=$?
  check "a link into a worktree is a FAIL with the fix" \
    'printf "%s\n" "$out" | grep -q "FAIL.*temporary git worktree.*setup-env.sh --only claude"'
  check "env-doctor exits 1 on it" '[ "$rc" -eq 1 ]'
  out="$(HOME="$H2" BU="$CLONE" bash "$CLONE/setup-env.sh" -y --only claude </dev/null 2>&1)"
  check "setup-env.sh turns it into a copy" '[ ! -L "$SK2/kit-common" ] && [ -f "$SK2/kit-common/bin/kit" ]'
  out="$(HOME="$H2" BU="$CLONE" bash "$CLONE/bin/env-doctor" 2>&1)"
  check "env-doctor then reports no worktree link" \
    'contains "$out" "no ~/.claude link points into a temporary git worktree"'
fi

echo
echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]
