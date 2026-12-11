#!/usr/bin/env bash
# -----------------------------------------------------------------------------
# File: env/tests/test-gu-update-to.sh
# Description: `gu update --to` and `gu-update --to`: switch branches, then
#              fast-forward. No network.
# -----------------------------------------------------------------------------
# Builds a temporary $WORK with two clones of local bare origins: alpha (default
# branch main) and beta (default branch master). Every refusal is checked twice:
# that it says so, and that the repo did not move. Nothing outside the temporary
# directory is touched.
#
# Usage: tests/test-gu-update-to.sh
# Exit:  0 all checks passed, 1 a check failed
# -----------------------------------------------------------------------------
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# The scripts under test resolve the repo from $BU. Pin it to this checkout.
export BU="$REPO"
unset GU_FORCE GU_STATUS GU_INTERACTIVE

U="$REPO/claude/skills/gu-common/bin/gu"
UP="$REPO/bin/gu-update"
TMP_BASE="${TMPDIR:-/tmp}"; TMP_BASE="${TMP_BASE%/}"
T="$(mktemp -d "$TMP_BASE/gu-update-to-test.XXXXXX")" || { echo "cannot create a temp dir" >&2; exit 1; }
[ -n "$T" ] && [ -d "$T" ] || { echo "cannot create a temp dir" >&2; exit 1; }
trap 'chmod -R u+w "$T" 2>/dev/null; rm -rf "$T"' EXIT

export HOME="$T/h" XDG_CONFIG_HOME="$T/h/.config"
mkdir -p "$HOME"
printf '[user]\n\tname = t\n\temail = t@t\n[commit]\n\tgpgsign = false\n' > "$HOME/.gitconfig"
export WORK="$T/work"
mkdir -p "$WORK" "$T/origin"
# A command that names no repo means "the one you are in": never let that be this checkout.
cd "$T" || exit 1

pass=0
fail=0
check() { # name, 0 to pass, [detail]
  if [ "$2" -eq 0 ]; then
    echo "  ok   $1"
    pass=$((pass + 1))
  else
    echo "  FAIL $1 ${3:-}"
    fail=$((fail + 1))
  fi
}
yes_if() { if "$@"; then echo 0; else echo 1; fi; }
has() { case "$1" in *"$2"*) echo 0 ;; *) echo 1 ;; esac; }
is() { if [ "$1" = "$2" ]; then echo 0; else echo 1; fi; }
on() { git -C "$WORK/$1" symbolic-ref --short HEAD; }
head_of() { git -C "$WORK/$1" rev-parse HEAD; }

gu() { RC=0; OUT=$(bash "$U" "$@" 2>&1 </dev/null) || RC=$?; }
up() { RC=0; OUT=$(bash "$UP" "$@" 2>&1 </dev/null) || RC=$?; }
# $1 the answers typed at the prompts, rest: gu-update arguments
ask() { local a="$1"; shift; RC=0; OUT=$(printf "$a" | GU_INTERACTIVE=1 bash "$UP" "$@" 2>&1) || RC=$?; }

mkrepo() { # $1 name, $2 default branch
  git init -q --bare -b "$2" "$T/origin/$1.git"
  git clone -q "$T/origin/$1.git" "$WORK/$1" 2>/dev/null
  git -C "$WORK/$1" checkout -q -B "$2"
  printf 'one\n' > "$WORK/$1/f"
  printf 'one\n' > "$WORK/$1/g"
  git -C "$WORK/$1" add f g
  git -C "$WORK/$1" commit -q -m one
  git -C "$WORK/$1" push -q -u origin "$2"
  git -C "$WORK/$1" remote set-head origin "$2"
}
# Someone else pushes a change to file $3 on branch $2 of repo $1.
remote_commit() {
  rm -rf "$T/other"
  git clone -q "$T/origin/$1.git" "$T/other"
  git -C "$T/other" checkout -q "$2"
  date +%s%N >> "$T/other/$3"
  echo "$RANDOM" >> "$T/other/$3"
  git -C "$T/other" commit -q -am "remote change to $3"
  git -C "$T/other" push -q origin "$2"
}
at_origin() { is "$(head_of "$1")" "$(git -C "$T/origin/$1.git" rev-parse "$2")"; }

mkrepo alpha main
mkrepo beta master
# alpha: a local feature branch, and a branch that exists only on origin.
git -C "$WORK/alpha" branch feature
git -C "$WORK/alpha" push -q origin main:release
git -C "$WORK/alpha" fetch -q

echo "1. switch to a local branch and fast-forward it"
git -C "$WORK/alpha" switch -q feature
remote_commit alpha main f
gu update --to main alpha
check "exit 0" "$RC" "$OUT"
check "now on main" "$(is "$(on alpha)" main)"
check "main is at origin" "$(at_origin alpha main)"
check "says how to go back" "$(has "$OUT" "back: gu br --switch feature alpha")" "$OUT"
gu update --to main alpha
check "a second run only reports current" "$(has "$OUT" "current: alpha main")" "$OUT"

echo "2. a branch that is only on origin is created tracking it"
gu update --to release alpha
check "exit 0" "$RC" "$OUT"
check "now on release" "$(is "$(on alpha)" release)"
check "it tracks origin/release" "$(is "$(git -C "$WORK/alpha" rev-parse --abbrev-ref '@{u}')" origin/release)"

echo "3. a missing branch moves nothing without -f"
before=$(head_of alpha)
gu update --to mian alpha
check "refused with exit 2" "$(is "$RC" 2)" "$OUT"
check "names the default branch" "$(has "$OUT" "uses the default branch, main")" "$OUT"
check "still on release" "$(is "$(on alpha)" release)"
check "HEAD did not move" "$(is "$(head_of alpha)" "$before")"
gu update --to mian alpha -f
check "-f uses the default branch" "$(is "$(on alpha)" main)" "$OUT"
check "and says so" "$(has "$OUT" "using its default branch, main")" "$OUT"
git -C "$WORK/alpha" switch -q release
gu update --to mian alpha --force
check "--force is the same as -f" "$(is "$(on alpha)" main)" "$OUT"

echo "4. --dry-run changes nothing"
git -C "$WORK/alpha" switch -q feature
gu update --to main alpha --dry-run
check "prints the plan" "$(has "$OUT" "plan|feature|main|exact|0")" "$OUT"
gu update --to mian alpha --dry-run
check "marks a fallback" "$(has "$OUT" "plan|feature|main|fallback|0")" "$OUT"
check "still on feature" "$(is "$(on alpha)" feature)"

echo "5. uncommitted changes come along, byte for byte"
printf 'local edit\n' >> "$WORK/alpha/g"
printf 'untracked\n' > "$WORK/alpha/note"
sum=$(cat "$WORK/alpha/g" "$WORK/alpha/note" | cksum)
remote_commit alpha main f
gu update --to main alpha
check "exit 0" "$RC" "$OUT"
check "switched and updated" "$(at_origin alpha main)" "$OUT"
check "edits are unchanged" "$(is "$(cat "$WORK/alpha/g" "$WORK/alpha/note" | cksum)" "$sum")"
check "nothing was stashed" "$(is "$(git -C "$WORK/alpha" stash list)" "")"

echo "6. incoming commits that touch an edited file leave it alone"
remote_commit alpha main g
before=$(head_of alpha)
gu update --to main alpha
check "exit 2" "$(is "$RC" 2)" "$OUT"
check "says why" "$(has "$OUT" "touch files you have edited")" "$OUT"
check "HEAD did not move" "$(is "$(head_of alpha)" "$before")"
check "edits are unchanged" "$(is "$(cat "$WORK/alpha/g" "$WORK/alpha/note" | cksum)" "$sum")"
git -C "$WORK/alpha" checkout -q -- g
rm -f "$WORK/alpha/note"
gu update --to main alpha
check "once the edit is gone it updates" "$(at_origin alpha main)" "$OUT"

echo "7. a diverged branch is switched to, not updated"
git -C "$WORK/alpha" commit -q --allow-empty -m local
remote_commit alpha main f
git -C "$WORK/alpha" switch -q feature
before=$(git -C "$WORK/alpha" rev-parse main)
gu update --to main alpha
check "exit 2" "$(is "$RC" 2)" "$OUT"
check "says diverged" "$(has "$OUT" "diverged")" "$OUT"
check "on main, which did not move" "$(is "$(on alpha) $(head_of alpha)" "main $before")"
git -C "$WORK/alpha" reset -q --hard origin/main

echo "8. -f never passes a lock or a branch held by a worktree"
git -C "$WORK/alpha" switch -q feature
gu lock alpha
gu update --to main alpha -f
check "locked: refused" "$(has "$OUT" "REFUSED: locked")" "$OUT"
check "locked: did not switch" "$(is "$(on alpha)" feature)"
gu unlock alpha
git -C "$WORK/alpha" worktree add -q "$T/wt-release" release
gu update --to release alpha -f
check "worktree: refused" "$(has "$OUT" "checked out at")" "$OUT"
check "worktree: did not switch" "$(is "$(on alpha)" feature)"
git -C "$WORK/alpha" worktree remove "$T/wt-release"

echo "9. bad arguments"
gu update --to alpha
check "--to takes the next word as the branch, not the repo" "$(yes_if [ "$RC" -ne 0 ])" "$OUT"
gu update --ff --to main alpha
check "--to with --ff is refused" "$(has "$OUT" "drop --ff")" "$OUT"
gu update --ff alpha --dry-run
check "--dry-run needs --to" "$(has "$OUT" "go with --to")" "$OUT"

echo "10. gu-update --to: without a terminal a missing branch changes nothing"
# alpha has main; beta only has master.
git -C "$WORK/alpha" switch -q feature
git -C "$WORK/beta" switch -q -c topic
snapshot() { echo "$(on alpha) $(on beta)"; }
up --all --to main
check "no flags: exit 1" "$(is "$RC" 1)" "$OUT"
check "no flags: nothing moved" "$(is "$(snapshot)" "feature topic")"
check "no flags: names the repo" "$(has "$OUT" "not found in: beta")" "$OUT"
up --all --to main -y
check "-y: exit 1" "$(is "$RC" 1)" "$OUT"
check "-y: nothing moved" "$(is "$(snapshot)" "feature topic")"

echo "11. gu-update --to: the prompt"
ask '\n' --all --to main
check "Enter cancels with exit 0" "$RC" "$OUT"
check "Enter: nothing moved" "$(is "$(snapshot)" "feature topic")"
check "says how many lack it" "$(has "$OUT" "not found in 1 of 2 repos")" "$OUT"
check "shows the fallback" "$(has "$OUT" "topic -> master")" "$OUT"
ask 's\ny\n' --all --to main
check "s: the repo with the branch switches" "$(is "$(on alpha)" main)" "$OUT"
check "s: the other stays" "$(is "$(on beta)" topic)" "$OUT"
check "s: and is reported" "$(has "$OUT" "beta (no branch main; skipped)")" "$OUT"
git -C "$WORK/alpha" switch -q feature
ask 'd\nn\n' --all --to main
check "d then n: nothing moved" "$(is "$(snapshot)" "feature topic")" "$OUT"
ask 'd\ny\n' --all --to main
check "d then y: each lands on its branch" "$(is "$(snapshot)" "main master")" "$OUT"
check "exit 0" "$RC" "$OUT"
ask '\n' --all --to mian
check "a typo is called out" "$(has "$OUT" "not found in any of 2 repo(s). Check the spelling.")" "$OUT"

echo "12. gu-update --to: -f, --force and --dry-run"
for flag in -f --force; do
  git -C "$WORK/alpha" switch -q feature
  git -C "$WORK/beta" switch -q topic
  up --all --to main "$flag"
  check "$flag: exit 0" "$RC" "$OUT"
  check "$flag: main, and beta's default" "$(is "$(snapshot)" "main master")" "$OUT"
done
git -C "$WORK/alpha" switch -q feature
git -C "$WORK/beta" switch -q topic
up --all --to main --dry-run
check "--dry-run: exit 0" "$RC" "$OUT"
check "--dry-run: lists the fallback" "$(has "$OUT" "default branch")" "$OUT"
check "--dry-run: nothing moved" "$(is "$(snapshot)" "feature topic")"
gu lock alpha
up --all --to main -f
check "-f skips a locked repo" "$(is "$(snapshot)" "feature master")" "$OUT"
check "and reports it" "$(has "$OUT" "locked")" "$OUT"
gu unlock alpha
up alpha --to main -y
check "a named repo with the branch needs only -y" "$(is "$(on alpha)" main)" "$OUT"
up --to
check "--to without a branch is refused" "$(has "$OUT" "--to needs a branch")" "$OUT"

echo
echo "passed: $pass   failed: $fail"
[ "$fail" -eq 0 ]
