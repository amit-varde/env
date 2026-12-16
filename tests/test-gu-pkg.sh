#!/usr/bin/env bash
# -----------------------------------------------------------------------------
# File: env/tests/test-gu-pkg.sh
# Description: env finds the published gu package, and stops when it is missing
# -----------------------------------------------------------------------------
# env holds no copy of gu or env-scan. lib/gu-pkg.bash finds them, and the
# pre-commit hook, gu-push and gu-update depend on that answer. The one failure
# that must not happen: a missing scanner that lets a commit through.
#
# Fake tools in a throwaway folder stand in for the package, so nothing here
# needs gu installed or the network.
#
# Usage: tests/test-gu-pkg.sh
# Exit:  0 all checks passed, 1 a check failed
# -----------------------------------------------------------------------------
# shellcheck disable=SC2016,SC2034  # check() evals the single-quoted conditions, which read these variables
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
export BU="$REPO"

TMP_BASE="${TMPDIR:-/tmp}"; TMP_BASE="${TMP_BASE%/}"
T="$(mktemp -d "$TMP_BASE/gu-pkg-test.XXXXXX")" || { echo "cannot create a temp dir" >&2; exit 1; }
trap 'rm -rf "$T"' EXIT
export HOME="$T/home" SETUP_ENV_LOG="$T/setup-env.log"
export GIT_CONFIG_NOSYSTEM=1
mkdir -p "$HOME"
unset GU_PKG_DIR
# No gu from the machine: only the system folders are on PATH.
BASE_PATH="/usr/bin:/bin:/usr/sbin:/sbin"

pass=0
fail=0
check() {
    if eval "$2"; then echo "  ok   $1"; pass=$((pass + 1))
    else echo "  FAIL $1"; [ -z "${out:-}" ] || printf '%s\n' "$out" | sed 's/^/       | /'; fail=$((fail + 1)); fi
}
contains() { case "$1" in *"$2"*) return 0 ;; esac; return 1; }

# fake DIR NAME: a tool that records how it was called
fake() {
    mkdir -p "$1"
    printf '#!/bin/sh\necho "$0 $*" >> "%s/calls"\n' "$T" > "$1/$2"
    chmod +x "$1/$2"
}
# pkg SNIPPET: run SNIPPET with common.bash and gu-pkg.bash loaded
pkg() { PATH="${PKG_PATH:-$BASE_PATH}" bash -c 'source "$BU/lib/common.bash"; source "$BU/lib/gu-pkg.bash"; '"$1"; }

echo "finding the tools"
fake "$T/checkout/bin" env-scan
fake "$T/checkout/plugins/gu/bin" gu
fake "$T/onpath" env-scan
out="$(GU_PKG_DIR="$T/checkout" PKG_PATH="$T/onpath:$BASE_PATH" pkg 'gu_pkg_find env-scan; gu_pkg_find gu' 2>&1)"
check "GU_PKG_DIR wins over PATH, with gu in the plugin folder" \
    '[ "$out" = "$T/checkout/bin/env-scan
$T/checkout/plugins/gu/bin/gu" ]'
out="$(GU_PKG_DIR="$T/empty" PKG_PATH="$T/onpath:$BASE_PATH" pkg 'gu_pkg_find env-scan' 2>&1)"; rc=$?
check "a GU_PKG_DIR without the tool finds nothing else" '[ "$rc" -eq 1 ] && [ -z "$out" ]'
out="$(PKG_PATH="$T/onpath:$BASE_PATH" pkg 'gu_pkg_find env-scan' 2>&1)"
check "PATH is used without GU_PKG_DIR" '[ "$out" = "$T/onpath/env-scan" ]'
out="$(pkg 'gu_pkg_bin_dirs' 2>&1)"
check "bin_dirs of gu.yaml are read, with ~ expanded" 'contains "$out" "$HOME/.local/bin" && contains "$out" /opt/homebrew/bin'
out="$(pkg 'gu_pkg_need no-such-tool' 2>&1)"; rc=$?
check "a missing tool names the fix" '[ "$rc" -eq 1 ] && contains "$out" "setup-env.sh --only gu"'

echo "the pre-commit hook"
git init -q "$T/repo"
git -C "$T/repo" config user.email test@example.invalid   # env-scan:ignore - .invalid is reserved and unroutable
git -C "$T/repo" config user.name test
git -C "$T/repo" config commit.gpgsign false
pkg 'hook_body' > "$T/hook"
check "it is a shell script that parses" 'head -n 1 "$T/hook" | grep "^#!/bin/sh" >/dev/null && sh -n "$T/hook"'
check "it also looks in the bin_dirs of gu.yaml" 'grep -F "\$HOME/.local/bin" "$T/hook" >/dev/null && grep -F /opt/homebrew/bin "$T/hook" >/dev/null'
# Only the home folder is searched in these checks: a gu installed on this
# machine must not decide the result.
sed 's|^for dir in .*; do$|for dir in "$HOME/.local/bin"; do|' "$T/hook" > "$T/repo/.git/hooks/pre-commit"
chmod +x "$T/repo/.git/hooks/pre-commit"
commit() { # commit PATH FILE
    : > "$T/repo/$2" && git -C "$T/repo" add "$2" && PATH="$1" git -C "$T/repo" commit -q -m "$2" 2>&1
}
out="$(commit "$BASE_PATH" a)"; rc=$?
check "without env-scan the commit is refused" '[ "$rc" -ne 0 ] && contains "$out" "cannot be scanned"'
: > "$T/calls"
out="$(commit "$T/onpath:$BASE_PATH" b)"; rc=$?
check "with env-scan on PATH it runs, told the repo" \
    '[ "$rc" -eq 0 ] && grep "onpath/env-scan --repo .*/repo --staged" "$T/calls" >/dev/null'
fake "$HOME/.local/bin" env-scan
: > "$T/calls"
out="$(commit "$BASE_PATH" c)"; rc=$?
check "off PATH it is found in a bin_dir" '[ "$rc" -eq 0 ] && grep "\.local/bin/env-scan --repo" "$T/calls" >/dev/null'
printf '#!/bin/sh\nexit 1\n' > "$HOME/.local/bin/env-scan"
out="$(commit "$BASE_PATH" d)"; rc=$?
check "a finding refuses the commit" '[ "$rc" -ne 0 ]'

echo "gu-push and gu-update"
for t in gu-push gu-update; do
    out="$(GU_PKG_DIR="$T/empty" bash "$REPO/bin/$t" --dry-run </dev/null 2>&1)"; rc=$?
    check "$t stops when gu is not installed" '[ "$rc" -eq 1 ] && contains "$out" "gu is not installed"'
done

echo "dead skill links"
SKILLS="$HOME/.claude/skills"
mkdir -p "$SKILLS" "$T/other-skill"
ln -s "$REPO/claude/skills/gu-gone" "$SKILLS/gu-gone"
ln -s "$T/nowhere" "$SKILLS/elsewhere"
ln -s "$T/other-skill" "$SKILLS/live"
out="$(SKILLS="$SKILLS" pkg 'ENV_LINK_DIR="$BU"; claude_prune_skill_links "$SKILLS"' 2>&1)"
check "a dead link into this repo's skills is removed" '[ ! -L "$SKILLS/gu-gone" ]'
check "a dead link to somewhere else is left" '[ -L "$SKILLS/elsewhere" ]'
check "a live link is left" '[ -L "$SKILLS/live" ]'

echo
echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]
