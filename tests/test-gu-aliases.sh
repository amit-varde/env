#!/usr/bin/env bash
# -----------------------------------------------------------------------------
# File: env/tests/test-gu-aliases.sh
# Description: the gu-* aliases match the installed gu, and load from the right file
# -----------------------------------------------------------------------------
# skel/dotfiles/alias gives gu's commands short names. gu comes from its own
# package, so a command renamed there would leave an alias that fails only when
# someone types it. These checks cover:
#
#   1. every gu-* and wt* alias names a command `gu help` lists;
#   2. gu-update-all runs `gu update` only for repos that just need a
#      fast-forward, and changes nothing without a yes (fake gu, bash and zsh);
#   3. gu-update-all moves a real repo that is behind, and leaves one with local
#      edits alone (the installed gu, throwaway repos);
#   4. env.sh loads ~/.config/env/aliases when it is there, else the repo's file.
#
# Nothing outside a temporary folder is read or written, and no network is used.
#
# Usage: tests/test-gu-aliases.sh
# Needs: gu installed (or GU_PKG_DIR naming a good-utils checkout)
# Exit:  0 all checks passed, 1 a check failed
# -----------------------------------------------------------------------------
# shellcheck disable=SC2016,SC2034  # single-quoted scripts expand in the shell under test
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# env.sh exports BU into every configured shell, so pin it: a developer running
# this from their own shell would otherwise test another checkout.
export BU="$REPO"
ALIAS="$REPO/skel/dotfiles/alias"

GU="$(command -v gu || true)"
[ -n "${GU_PKG_DIR:-}" ] && GU="$GU_PKG_DIR/plugins/gu/bin/gu"
[ -x "$GU" ] || { echo "gu is not installed. Fix: env-install gu, or set GU_PKG_DIR (scripts/fetch-gu.sh)" >&2; exit 1; }

TMP_BASE="${TMPDIR:-/tmp}"; TMP_BASE="${TMP_BASE%/}"
T="$(mktemp -d "$TMP_BASE/gu-alias-test.XXXXXX")" || { echo "cannot create a temp dir" >&2; exit 1; }
T="$(cd "$T" && pwd -P)"
trap 'rm -rf "$T"' EXIT
export HOME="$T/home" GIT_CONFIG_NOSYSTEM=1
mkdir -p "$HOME"
unset XDG_CONFIG_HOME

pass=0
fail=0
check() { # label status [detail]
    if [ "$2" -eq 0 ]; then echo "  ok   $1"; pass=$((pass + 1))
    else echo "  FAIL $1"; [ -z "${3:-}" ] || printf '%s\n' "$3" | sed 's/^/       | /'; fail=$((fail + 1)); fi
}
ok_if() { if "$@"; then echo 0; else echo 1; fi; }
contains() { case "$1" in *"$2"*) return 0 ;; esac; return 1; }

SHELLS="bash"
if command -v zsh >/dev/null 2>&1; then
    SHELLS="bash zsh"
elif [ -n "${CI:-}" ]; then
    check "zsh is installed (required when CI is set)" 1 "install zsh in the workflow"
else
    echo "  skip zsh not installed (set CI=1 to make this a failure instead)"
fi
# in_shell SHELL SCRIPT [ARG...]: a clean shell with the alias file sourced.
in_shell() {
    local sh="$1" script="$2" flags; shift 2
    if [ "$sh" = zsh ]; then flags="-f"; else flags="--noprofile --norc"; fi
    # shellcheck disable=SC2086
    "$sh" $flags -c 'source "$ALIAS_FILE" || exit 98; source "$BU/lib/init-gu-update.bash" || exit 97; '"$script" _ "$@"
}
export ALIAS_FILE="$ALIAS"

# --- 1. every alias names a command gu has ----------------------------------
echo "aliases name real gu commands"
commands="$("$GU" help 2>&1 | sed -n 's/^  \([a-z][a-z-]*\) .*/\1/p')"
check "gu help lists commands to compare with" "$(ok_if contains "$commands" worktree)" "$commands"
bad=""; count=0
while IFS=' ' read -r name cmd; do
    count=$((count + 1))
    printf '%s\n' "$commands" | grep -qx -- "$cmd" || bad="$bad $name->gu $cmd"
done <<EOF
$(sed -n "s/^alias \(gu-[a-z-]*\)='gu \([a-z-]*\).*/\1 \2/p; s/^alias \(wt[a-z-]*\)='gu \([a-z-]*\).*/\1 \2/p" "$ALIAS")
EOF
check "all of them exist in this gu" "$(ok_if [ -z "$bad" ])" "unknown:$bad"
check "the 29 gu-* and 7 wt* aliases are all read" "$(ok_if [ "$count" -eq 36 ])" "found $count"

# --- 2. gu-update-all against a fake gu -------------------------------------
echo "gu-update-all runs only safe updates"
FAKE="$T/fake"; mkdir -p "$FAKE"
cat > "$FAKE/gu" <<'EOF'
#!/bin/sh
case "$1" in
    ws) cat "$PLAN" ;;
    update) echo "$*" >> "$CALLS"; [ "$3" != "${FAIL_REPO:-}" ] || exit 2 ;;
esac
EOF
chmod +x "$FAKE/gu"
export CALLS="$T/calls" PLAN="$T/plan"
HEADER='repo|branch|upstream|behind/ahead|default|default_behind/ahead|dirty|untracked|stash|op|last commit|notes|bucket|depth'
row() { printf '%s|main|origin/main|0/0|main|0/0|0|0|0|-|now|%s|%s|%s\n' "$1" "$2" "$3" "$4"; }
{
    echo "$HEADER"
    row behind '' FF 0
    row on-feature '' DEFAULT 1
    echo '  sub|main|origin/main|-|-|-|0|0|0|-|now|'
    row current '' CURRENT 0
    row diverged 'MERGE_CONFLICT' DECIDE 0
    row frozen '' LOCKED 0
} > "$PLAN"
want='update --ff behind --recursive 0
update --default on-feature --recursive 1'

for sh in $SHELLS; do
    : > "$CALLS"
    out="$(PATH="$FAKE:$PATH" in_shell "$sh" 'gu-update-all -n' 2>&1)"; rc=$?
    check "$sh: -n updates nothing and reports repos needing attention" \
        "$([ "$rc" -eq 2 ] && [ ! -s "$CALLS" ] && echo 0 || echo 1)" "rc=$rc $out"

    : > "$CALLS"
    out="$(PATH="$FAKE:$PATH" in_shell "$sh" 'gu-update-all -y' 2>&1)"; rc=$?
    check "$sh: -y updates the two fast-forwards and nothing else" \
        "$(ok_if [ "$(cat "$CALLS")" = "$want" ])" "$(cat "$CALLS"; echo "$out")"
    check "$sh: lists what it left alone, and exits 2" \
        "$([ "$rc" -eq 2 ] && contains "$out" "diverged (DECIDE: MERGE_CONFLICT)" && contains "$out" "frozen (LOCKED)" && echo 0 || echo 1)" "rc=$rc $out"

    : > "$CALLS"
    out="$(PATH="$FAKE:$PATH" in_shell "$sh" 'gu-update-all' 2>&1 </dev/null)"; rc=$?
    check "$sh: without a terminal or -y it changes nothing and exits 1" \
        "$([ "$rc" -eq 1 ] && [ ! -s "$CALLS" ] && echo 0 || echo 1)" "rc=$rc $out"

    out="$(PATH="$FAKE:$PATH" in_shell "$sh" 'gu-update-all --to main' 2>&1)"; rc=$?
    check "$sh: an unknown option is refused" "$(ok_if [ "$rc" -eq 1 ])" "rc=$rc $out"
done

{ echo "$HEADER"; row current '' CURRENT 0; } > "$PLAN"
: > "$CALLS"
out="$(PATH="$FAKE:$PATH" in_shell bash 'gu-update-all' 2>&1 </dev/null)"; rc=$?
check "nothing to do exits 0 without asking" \
    "$([ "$rc" -eq 0 ] && [ ! -s "$CALLS" ] && echo 0 || echo 1)" "rc=$rc $out"

# --- 3. gu-update-all against the installed gu ------------------------------
echo "gu-update-all with the installed gu"
GIT=(git -c user.name=t -c user.email=t@t -c commit.gpgsign=false -c init.defaultBranch=main)
export WORK="$T/work"; mkdir -p "$WORK"
(
    cd "$T" || exit 1
    for r in behind edited; do
        "${GIT[@]}" init -q --bare "$r.git"
        "${GIT[@]}" clone -q "$r.git" "seed-$r" 2>/dev/null
        echo one > "seed-$r/file"
        "${GIT[@]}" -C "seed-$r" add file && "${GIT[@]}" -C "seed-$r" commit -qm one
        "${GIT[@]}" -C "seed-$r" push -q origin HEAD:main
        git -C "$r.git" symbolic-ref HEAD refs/heads/main
        "${GIT[@]}" clone -q "$r.git" "work/$r"
        echo two > "seed-$r/file"
        "${GIT[@]}" -C "seed-$r" commit -qam two && "${GIT[@]}" -C "seed-$r" push -q origin HEAD:main
    done
    echo mine > work/edited/file
) >"$T/setup.log" 2>&1 || check "throwaway repos are built" 1 "$(cat "$T/setup.log")"

GUDIR="$(dirname "$GU")"
out="$(PATH="$GUDIR:$PATH" in_shell bash 'gu-update-all -y' 2>&1 </dev/null)"; rc=$?
check "the repo that was behind is fast-forwarded" \
    "$(ok_if [ "$(cat "$WORK/behind/file" 2>/dev/null)" = two ])" "rc=$rc $out"
check "the repo with local edits keeps them, and the exit code says so" \
    "$([ "$(cat "$WORK/edited/file" 2>/dev/null)" = mine ] && [ "$rc" -eq 2 ] && echo 0 || echo 1)" "rc=$rc $out"

# --- 4. which alias file env.sh loads ---------------------------------------
echo "env.sh loads your copy, else the repo's file"
probe() { # shell -> prints repo|copy
    local flags
    if [ "$1" = zsh ]; then flags="-f"; else flags="--noprofile --norc"; fi
    # shellcheck disable=SC2086
    "$1" $flags -c 'source "$BU/env.sh" >/dev/null 2>&1
        if alias env_alias_copy_marker >/dev/null 2>&1; then echo copy
        elif alias gu-status >/dev/null 2>&1; then echo repo; fi'
}
for sh in $SHELLS; do
    rm -rf "$HOME/.config"
    got="$(probe "$sh")"
    check "$sh: without a copy, the repo's file" "$(ok_if [ "$got" = repo ])" "got: $got"
    mkdir -p "$HOME/.config/env"
    echo "alias env_alias_copy_marker=true" > "$HOME/.config/env/aliases"
    got="$(probe "$sh")"
    check "$sh: with a copy, the copy" "$(ok_if [ "$got" = copy ])" "got: $got"
done

echo
echo "passed: $pass   failed: $fail"
[ "$fail" -eq 0 ]
