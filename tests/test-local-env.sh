#!/usr/bin/env bash
# -----------------------------------------------------------------------------
# File: env/tests/test-local-env.sh
# Description: interactive shells source home Unix env files and ./.env after cd
# -----------------------------------------------------------------------------
# lib/init-local-env.bash loads typical home files (~/.alias and friends) and a
# directory's .env when an interactive bash or zsh starts or cds. These checks
# run in throwaway directories:
#
#   1. a non-interactive load of env.sh does not source .env or ~/.alias and
#      prints nothing;
#   2. an interactive shell sources ~/.alias, ~/.aliases, ~/.alias.local and
#      ~/alias.user when they exist, with .alias.local last;
#   3. an interactive shell that starts in a directory with .env prints
#      "loading local .env at <pwd>" and has the variable;
#   4. cd into a directory with .env does the same; cd into one without stays
#      silent;
#   5. re-sourcing env.sh does not print the note a second time at startup, and
#      a later cd still prints it once.
#
# Usage: tests/test-local-env.sh
# Exit:  0 all checks passed, 1 a check failed
# -----------------------------------------------------------------------------
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
export BU="$REPO"

T="$(mktemp -d "${TMPDIR:-/tmp}/local-env.XXXXXX")" || exit 1
trap 'rm -rf "$T"' EXIT
pass=0; fail=0
check() {
    if [ "$2" -eq 0 ]; then echo "  ok   $1"; pass=$((pass + 1)); else echo "  FAIL $1 ${3:-}"; fail=$((fail + 1)); fi
}

[ -f "$REPO/env.sh" ] || { echo "no env.sh at $REPO"; exit 1; }
[ -f "$REPO/lib/init-local-env.bash" ] || { echo "no lib/init-local-env.bash"; exit 1; }

HOME_DIR="$T/home"
mkdir -p "$HOME_DIR"
WITH="$T/with"
WITHOUT="$T/without"
mkdir -p "$WITH" "$WITHOUT"
printf 'LOCAL_ENV_PROOF=from-dotenv\n' > "$WITH/.env"

# Run an interactive shell with cwd already set. Prints stdout; stderr is kept
# in $T/err. Job-control warnings from bash -i without a tty are ignored.
run_i() { # shell cwd script
    local sh="$1" cwd="$2" script="$3"
    : > "$T/err"
    case "$sh" in
        zsh)  (cd "$cwd" && HOME="$HOME_DIR" zsh -f -i -c "$script") > "$T/out" 2>"$T/err" ;;
        bash) (cd "$cwd" && HOME="$HOME_DIR" bash --noprofile --norc -i -c "$script") > "$T/out" 2>"$T/err" ;;
    esac
    RC=$?
    OUT="$(cat "$T/out")"
}

LOAD="source '$REPO/env.sh'"
NOTE="loading local .env at "

# --- non-interactive: env.sh must not load .env or home alias files ----------
printf 'HOME_ALIAS_PROOF=from-alias\n' > "$HOME_DIR/.alias"
for sh in zsh bash; do
    if [ "$sh" = zsh ] && ! command -v zsh >/dev/null 2>&1; then
        if [ -n "${CI:-}" ]; then
            check "zsh is installed (required when CI is set)" 1 "(install zsh in the workflow)"
        else
            echo "  skip zsh not installed (set CI=1 to make this a failure instead)"
        fi
        continue
    fi
    : > "$T/err"
    case "$sh" in
        zsh)  (cd "$WITH" && HOME="$HOME_DIR" zsh -f -c "$LOAD; printf 'VAL=%s\nALIAS=%s\n' \"\${LOCAL_ENV_PROOF:-}\" \"\${HOME_ALIAS_PROOF:-}\"") > "$T/out" 2>"$T/err" ;;
        bash) (cd "$WITH" && HOME="$HOME_DIR" bash --noprofile --norc -c "$LOAD; printf 'VAL=%s\nALIAS=%s\n' \"\${LOCAL_ENV_PROOF:-}\" \"\${HOME_ALIAS_PROOF:-}\"") > "$T/out" 2>"$T/err" ;;
    esac
    OUT="$(cat "$T/out")"
    check "$sh: a non-interactive load does not source .env or ~/.alias" \
        "$([ "$OUT" = "VAL=
ALIAS=" ] && ! grep -q 'loading local .env' "$T/out" && echo 0 || echo 1)" \
        "(out: $(printf '%s' "$OUT" | tr '\n' ' ') err: $(tr '\n' ' ' < "$T/err"))"
done
rm -f "$HOME_DIR/.alias"

probe() { # shell
    local sh="$1"

    printf 'HOME_ORDER="${HOME_ORDER}alias"\n' > "$HOME_DIR/.alias"
    printf 'HOME_ORDER="${HOME_ORDER}aliases"\n' > "$HOME_DIR/.aliases"
    printf 'HOME_ORDER="${HOME_ORDER}user"\n' > "$HOME_DIR/alias.user"
    printf 'HOME_ORDER="${HOME_ORDER}local"\nHOME_ALIAS_PROOF=from-local\n' > "$HOME_DIR/.alias.local"

    run_i "$sh" "$WITHOUT" "$LOAD
printf 'ORDER=%s\nPROOF=%s\n' \"\${HOME_ORDER:-}\" \"\${HOME_ALIAS_PROOF:-}\"
"
    check "$sh: interactive load sources home alias files, .local last" \
        "$(printf '%s\n' "$OUT" | grep -qx 'ORDER=aliasaliasesuserlocal' && printf '%s\n' "$OUT" | grep -qx 'PROOF=from-local' && echo 0 || echo 1)" \
        "(out: $(printf '%s' "$OUT" | tr '\n' ' '))"

    rm -f "$HOME_DIR/.alias" "$HOME_DIR/.aliases" "$HOME_DIR/alias.user" "$HOME_DIR/.alias.local"

    run_i "$sh" "$WITH" "$LOAD
printf 'VAL=%s\n' \"\${LOCAL_ENV_PROOF:-}\"
"
    check "$sh: starting in a directory with .env loads it" \
        "$(printf '%s\n' "$OUT" | grep -q "^${NOTE}" && printf '%s\n' "$OUT" | grep -qx 'VAL=from-dotenv' && echo 0 || echo 1)" \
        "(out: $(printf '%s' "$OUT" | tr '\n' ' '))"

    run_i "$sh" "$WITHOUT" "$LOAD
cd '$WITH'
printf 'VAL=%s\n' \"\${LOCAL_ENV_PROOF:-}\"
cd '$WITHOUT'
echo LEFT
"
    check "$sh: cd into a directory with .env loads it" \
        "$(printf '%s\n' "$OUT" | grep -q "^${NOTE}" && printf '%s\n' "$OUT" | grep -qx 'VAL=from-dotenv' && echo 0 || echo 1)" \
        "(out: $(printf '%s' "$OUT" | tr '\n' ' '))"
    check "$sh: cd into a directory without .env stays silent" \
        "$([ "$(printf '%s\n' "$OUT" | grep -c "^${NOTE}")" -eq 1 ] && printf '%s\n' "$OUT" | grep -qx LEFT && echo 0 || echo 1)" \
        "(out: $(printf '%s' "$OUT" | tr '\n' ' '))"

    run_i "$sh" "$WITHOUT" "$LOAD
$LOAD
cd '$WITH'
printf 'VAL=%s\n' \"\${LOCAL_ENV_PROOF:-}\"
"
    notes="$(printf '%s\n' "$OUT" | grep -c "^${NOTE}" || true)"
    check "$sh: re-sourcing env.sh does not load twice, and cd still loads once" \
        "$([ "$notes" -eq 1 ] && printf '%s\n' "$OUT" | grep -qx 'VAL=from-dotenv' && echo 0 || echo 1)" \
        "(notes=$notes out: $(printf '%s' "$OUT" | tr '\n' ' '))"
}

if command -v zsh >/dev/null 2>&1; then
    probe zsh
elif [ -n "${CI:-}" ]; then
    check "zsh is installed (required when CI is set)" 1 "(install zsh in the workflow)"
else
    echo "  skip zsh not installed (set CI=1 to make this a failure instead)"
fi
probe bash

echo
echo "passed: $pass   failed: $fail"
[ "$fail" -eq 0 ]
