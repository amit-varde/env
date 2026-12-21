#!/usr/bin/env bash
# -----------------------------------------------------------------------------
# File: env/tests/test-cursor-rules.sh
# Description: cursor-sync rules copies skel/cursor/rules into a project's .cursor/rules
# -----------------------------------------------------------------------------
# Throwaway HOME and WORK, no network. Also checks that this repo's own
# .cursor/rules/ copies match skel/cursor/rules/.
#
# Usage: tests/test-cursor-rules.sh
# Exit:  0 all checks passed, 1 a check failed
# -----------------------------------------------------------------------------
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
export BU="$REPO"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
export HOME="$T/home" WORK="$T/work"
mkdir -p "$HOME" "$WORK/a" "$WORK/b" "$WORK/plain"
git -C "$WORK/a" init -q; git -C "$WORK/b" init -q
CS="$REPO/bin/cursor-sync"
R=karpathy-guidelines.mdc

pass=0; fail=0
check() { if "${@:2}" >/dev/null 2>&1; then pass=$((pass+1)); echo "  ok   $1"; else fail=$((fail+1)); echo "  FAIL $1"; fi; }
same() { cmp -s "$1" "$2"; }

check "the repo ships the rule" test -f "$REPO/skel/cursor/rules/$R"
check "this repo's own copy matches skel/" same "$REPO/skel/cursor/rules/$R" "$REPO/.cursor/rules/$R"

"$CS" rules --all </dev/null >/dev/null 2>&1
check "--all copies into a git repo" same "$REPO/skel/cursor/rules/$R" "$WORK/a/.cursor/rules/$R"
check "--all copies into every git repo" same "$REPO/skel/cursor/rules/$R" "$WORK/b/.cursor/rules/$R"
check "--all skips a folder that is not a git repo" test ! -e "$WORK/plain/.cursor"

echo "mine" >> "$WORK/a/.cursor/rules/$R"
"$CS" rules "$WORK/a" </dev/null >/dev/null 2>&1
check "a differing rule is left alone without a terminal" grep -q mine "$WORK/a/.cursor/rules/$R"
"$CS" rules "$WORK/a" --force </dev/null >/dev/null 2>&1
check "--force replaces it" same "$REPO/skel/cursor/rules/$R" "$WORK/a/.cursor/rules/$R"
check "--force keeps a backup" bash -c "ls '$WORK'/a/.cursor/rules/$R.bak-* >/dev/null"

rm -rf "$WORK/b/.cursor"
"$CS" rules --dry-run "$WORK/b" </dev/null >/dev/null 2>&1
check "--dry-run writes nothing" test ! -e "$WORK/b/.cursor"
check "a stray argument to another subcommand is refused" bash -c "! '$CS' apply somedir"

echo; echo "passed $pass, failed $fail"
[ "$fail" -eq 0 ]
