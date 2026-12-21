#!/usr/bin/env bash
# -----------------------------------------------------------------------------
# File: env/tests/test-env-install.sh
# Description: env-install turns its shorthands into install.sh options
# -----------------------------------------------------------------------------
# A tool name and an option together ("env-install gu --mode update") once
# reached install.sh unchanged, which refused the bare name. These checks run
# the function under zsh and bash with a fake tools/install.sh that records its
# arguments, so nothing is installed.
#
# Usage: tests/test-env-install.sh
# Exit:  0 all checks passed, 1 a check failed
# -----------------------------------------------------------------------------
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
INSTALL_LIB="$REPO/lib/init-install.bash"
T="$(mktemp -d "${TMPDIR:-/tmp}/env-install.XXXXXX")" || exit 1
trap 'rm -rf "$T"' EXIT
pass=0; fail=0
check() {
    if [ "$2" -eq 0 ]; then echo "  ok   $1"; pass=$((pass + 1)); else echo "  FAIL $1 ${3:-}"; fail=$((fail + 1)); fi
}

[ -f "$INSTALL_LIB" ] || { echo "no install helpers at $INSTALL_LIB"; exit 1; }

# The fake installer prints one "<argument>" per argument, on one line.
mkdir -p "$T/tools"
cat > "$T/tools/install.sh" <<'EOF'
#!/usr/bin/env bash
printf '<%s>' "$@"
echo
exit "${FAKE_RC:-0}"
EOF
chmod +x "$T/tools/install.sh"

# run <shell> [flags] -- <env-install arguments>: sets OUT and RC. BU is changed
# after the install helpers are loaded, so the function finds the fake installer.
run() {
    local shell=()
    while [ "$1" != "--" ]; do shell+=("$1"); shift; done
    shift
    # The single-quoted script expands in the shell under test, not here.
    # shellcheck disable=SC2016
    OUT="$(BU="$REPO" FAKE_BU="$T" "${shell[@]}" -c '
        [ -n "${BASH_VERSION:-}" ] && shopt -s expand_aliases
        source "$1" || exit 98
        shift
        BU="$FAKE_BU"
        env-install "$@"
    ' _ "$INSTALL_LIB" "$@" 2>&1)"
    RC=$?
}

# expect <shell label> <arguments typed> <arguments install.sh must receive>
expect() {
    local typed="$2" want="$3"
    # shellcheck disable=SC2086  # split into words, as a typed command line is
    run "${SH[@]}" -- $typed
    check "$1: env-install ${typed:-(no arguments)}" \
        "$([ "$RC" -eq 0 ] && [ "$OUT" = "$want" ] && echo 0 || echo 1)" \
        "(rc=$RC got: $OUT want: $want)"
}

probe() { # label shell [flags]
    local label="$1"; shift
    SH=("$@")

    # No arguments: the installer gets none (printf still prints one empty pair).
    expect "$label" "" "<>"

    # Shorthands on their own.
    expect "$label" "gu" "<--tool><gu>"
    expect "$label" "gh python" "<--tool><gh><--tool><python>"
    expect "$label" "all" "<--all>"
    expect "$label" "missing" "<--missing>"
    expect "$label" "installed" "<--installed>"
    expect "$label" "update" "<--installed><--mode><update>"
    expect "$label" "reinstall" "<--all><--mode><reinstall>"

    # Shorthands together with options, in either order.
    expect "$label" "gu --mode update" "<--tool><gu><--mode><update>"
    expect "$label" "--mode update gu" "<--mode><update><--tool><gu>"
    expect "$label" "gu --dry-run" "<--tool><gu><--dry-run>"
    expect "$label" "gh python -y" "<--tool><gh><--tool><python><-y>"
    expect "$label" "update --dry-run" "<--installed><--mode><update><--dry-run>"

    # The value after --tool and --mode is never read as a shorthand.
    expect "$label" "--tool gu --mode update" "<--tool><gu><--mode><update>"
    expect "$label" "--all --mode reinstall" "<--all><--mode><reinstall>"
    expect "$label" "--installed --mode update" "<--installed><--mode><update>"
    expect "$label" "--mode update --tool gu" "<--mode><update><--tool><gu>"

    # The installer's exit status is the function's.
    FAKE_RC=3 run "${SH[@]}" -- gu --mode update
    check "$label: a failing installer is reported" "$([ "$RC" -eq 3 ] && echo 0 || echo 1)" "(rc=$RC)"
}

if command -v zsh >/dev/null 2>&1; then
    probe "zsh " zsh -f
elif [ -n "${CI:-}" ]; then
    check "zsh is installed (required when CI is set)" 1 "(install zsh in the workflow)"
else
    echo "  skip zsh not installed (set CI=1 to make this a failure instead)"
fi
probe "bash" bash --noprofile --norc

echo
echo "passed: $pass   failed: $fail"
[ "$fail" -eq 0 ]
