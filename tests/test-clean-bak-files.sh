#!/usr/bin/env bash
# -----------------------------------------------------------------------------
# File: env/tests/test-clean-bak-files.sh
# Description: clean-bak-files removes whatever matches, in both shells
# -----------------------------------------------------------------------------
# zsh stops a command when any one of its globs matches nothing, so a pair of
# rm globs would delete NOTHING unless every pattern had a match. These checks
# run the alias in throwaway directories under zsh and bash:
#
#   1. each pattern on its own is removed, with the other matching nothing;
#   2. an empty directory is not an error;
#   3. in a mixed directory only the intended files go: directories and files
#      below `.` are left alone; hidden *.bak and *.bak-* files are removed;
#   4. it prints nothing, exits 0 and leaves the shell's options as they were.
#
# Usage: tests/test-clean-bak-files.sh
# Exit:  0 all checks passed, 1 a check failed
# -----------------------------------------------------------------------------
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# env.sh exports BU into every configured shell, so without pinning it a
# developer running the tests from their own shell would test ANOTHER checkout.
export BU="$REPO"

ALIAS="$REPO/skel/dotfiles/alias"
T="$(mktemp -d "${TMPDIR:-/tmp}/clean-bak.XXXXXX")" || exit 1
trap 'rm -rf "$T"' EXIT
pass=0; fail=0
check() {
    if [ "$2" -eq 0 ]; then echo "  ok   $1"; pass=$((pass + 1)); else echo "  FAIL $1 ${3:-}"; fail=$((fail + 1)); fi
}

[ -f "$ALIAS" ] || { echo "no alias file at $ALIAS"; exit 1; }

# run_clean <dir> <shell> [flags]: run the alias inside <dir>. Sets OUT to all
# it printed (plus a line if a shell option changed) and RC to its status.
run_clean() {
    local dir="$1"; shift
    # The single-quoted script expands in the shell under test, not here.
    # shellcheck disable=SC2016
    OUT="$("$@" -c '
        cd "$1" || exit 99
        [ -n "${BASH_VERSION:-}" ] && shopt -s expand_aliases
        source "$2" || exit 98
        before="$(set -o; shopt -p 2>/dev/null)"
        eval clean-bak-files
        rc=$?
        [ "$(set -o; shopt -p 2>/dev/null)" = "$before" ] || echo "shell options changed"
        exit "$rc"
    ' _ "$dir" "$ALIAS" 2>&1)"
    RC=$?
}

# Everything left under a directory, one path per line, in a stable order.
listing() { (cd "$1" && find . ! -name . | LC_ALL=C sort); }

# expect <label> <dir> <listing wanted>: the last run was silent, exited 0 and
# left exactly the wanted paths.
expect() {
    local label="$1" dir="$2" want="$3" got
    got="$(listing "$dir")"
    check "$label" \
        "$([ "$RC" -eq 0 ] && [ -z "$OUT" ] && [ "$got" = "$want" ] && echo 0 || echo 1)" \
        "(rc=$RC output: $(printf '%s' "$OUT" | tr '\n' ' ') left: $(printf '%s' "$got" | tr '\n' ' '))"
}

probe() { # label shell [flags]
    local label="$1" d name; shift

    # One file per pattern, alone: the other pattern matches nothing.
    for name in a.bak .hidden.bak a.bak-20261220-180427 .zshrc.bak-20261220-180427 .zshrc.bak-20261220-180427-1; do
        d="$(mktemp -d "$T/one.XXXXXX")" || exit 1
        : > "$d/$name"
        run_clean "$d" "$@"
        expect "$label: removes $name when nothing else matches" "$d" ""
    done

    d="$(mktemp -d "$T/empty.XXXXXX")" || exit 1
    run_clean "$d" "$@"
    expect "$label: an empty directory is not an error" "$d" ""

    d="$(mktemp -d "$T/mixed.XXXXXX")" || exit 1
    mkdir "$d/sub" "$d/dir.bak" "$d/dir.bak-20261220-180427" "$d/target"
    : > "$d/sub/nested.bak"
    : > "$d/sub/nested.bak-1"
    : > "$d/target/inside"
    ln -s target "$d/link.bak"
    for name in a.bak .b.bak c.bak-20261220-180427 .zshrc.bak-20261220-180427-1 'with space.bak' '-n.bak'; do
        : > "$d/$name"
    done
    for name in keep.txt bak backup .hidden keep.bakx; do
        : > "$d/$name"
    done
    run_clean "$d" "$@"
    expect "$label: removes only the *.bak and *.bak-* files in ." "$d" \
"./.hidden
./backup
./bak
./dir.bak
./dir.bak-20261220-180427
./keep.bakx
./keep.txt
./sub
./sub/nested.bak
./sub/nested.bak-1
./target
./target/inside"
}

if command -v zsh >/dev/null 2>&1; then
    probe "zsh " zsh -f
elif [ -n "${CI:-}" ]; then
    # The failure this file guards against is zsh's alone, so skipping it in CI
    # would make a green build mean nothing.
    check "zsh is installed (required when CI is set)" 1 "(install zsh in the workflow)"
else
    echo "  skip zsh not installed (set CI=1 to make this a failure instead)"
fi
probe "bash" bash --noprofile --norc

echo
echo "passed: $pass   failed: $fail"
[ "$fail" -eq 0 ]
