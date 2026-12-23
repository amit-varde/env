#!/usr/bin/env bash
# -----------------------------------------------------------------------------
# File: env/tests/test-local-env.sh
# Description: interactive shells source home Unix env files and ./.env after cd
# -----------------------------------------------------------------------------
# env.sh loads typical home files (~/.alias and friends) and a
# directory's .env when an interactive bash or zsh starts or cds. These checks
# run in throwaway directories:
#
#   1. a non-interactive load of env.sh does not source .env or ~/.alias and
#      prints nothing;
#   2. an interactive shell sources ~/.alias, ~/.aliases, ~/.alias.local and
#      ~/.config/env/alias.user when they exist, with .alias.local last;
#   3. an interactive shell that starts in a directory with .env prints
#      "loading local .env at <pwd>" and has the variable;
#   4. cd into a directory with .env does the same; cd into one without stays
#      silent;
#   5. re-sourcing env.sh does not print the note a second time at startup, and
#      a later cd still prints it once.
#
#   6. a venv is activated in a project and its subfolders, deactivated on
#      leaving, and never one you activated yourself;
#   7. ENV_AUTOLOAD=0 asks, remembers yes and no
#      with a checksum, and skips without a terminal; env-allow and env-deny;
#   8. setup adds ENV_AUTOLOAD=1 to an old rc block once, and keeps your value.
#
# Usage: tests/test-local-env.sh
# Exit:  0 all checks passed, 1 a check failed
# -----------------------------------------------------------------------------
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
export BU="$REPO"
# The checks of 1-6 are about what loads; 7 sets the approval switch itself.
export ENV_AUTOLOAD=1
unset XDG_CONFIG_HOME ENV_AUTOLOAD_STATE VIRTUAL_ENV PYENV_VIRTUAL_ENV

T="$(mktemp -d "${TMPDIR:-/tmp}/local-env.XXXXXX")" || exit 1
trap 'rm -rf "$T"' EXIT
# A venv records the path it was made with; compare physical paths throughout.
T="$(cd "$T" && pwd -P)"
pass=0; fail=0
check() {
    if [ "$2" -eq 0 ]; then echo "  ok   $1"; pass=$((pass + 1)); else echo "  FAIL $1 ${3:-}"; fail=$((fail + 1)); fi
}

[ -f "$REPO/env.sh" ] || { echo "no env.sh at $REPO"; exit 1; }
[ -f "$REPO/lib/init-local-env.bash" ] || { echo "no lib/init-local-env.bash"; exit 1; }

HOME_DIR="$T/home"
mkdir -p "$HOME_DIR/.config/env"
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
    # The loader reports on stderr, so that $(cd dir && pwd) stays clean.
    ERR="$(cat "$T/err")"
}

LOAD="source '$REPO/env.sh'"
NOTE="loading local .env at "

# --- non-interactive: env.sh must not load .env or home alias files ----------
printf 'HOME_ALIAS_PROOF=from-alias\n' > "$HOME_DIR/.config/env/.alias"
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
rm -f "$HOME_DIR/.config/env/.alias"

probe() { # shell
    local sh="$1"

    printf 'HOME_ORDER="${HOME_ORDER}alias"\n' > "$HOME_DIR/.config/env/.alias"
    printf 'HOME_ORDER="${HOME_ORDER}aliases"\n' > "$HOME_DIR/.config/env/.aliases"
    printf 'HOME_ORDER="${HOME_ORDER}user"\n' > "$HOME_DIR/.config/env/alias.user"
    printf 'HOME_ORDER="${HOME_ORDER}local"\nHOME_ALIAS_PROOF=from-local\n' > "$HOME_DIR/.config/env/.alias.local"

    run_i "$sh" "$WITHOUT" "$LOAD
printf 'ORDER=%s\nPROOF=%s\n' \"\${HOME_ORDER:-}\" \"\${HOME_ALIAS_PROOF:-}\"
"
    check "$sh: interactive load sources home alias files, .local last" \
        "$(printf '%s\n' "$OUT" | grep -qx 'ORDER=aliasaliasesuserlocal' && printf '%s\n' "$OUT" | grep -qx 'PROOF=from-local' && echo 0 || echo 1)" \
        "(out: $(printf '%s' "$OUT" | tr '\n' ' '))"

    rm -f "$HOME_DIR/.config/env/.alias" "$HOME_DIR/.config/env/.aliases" "$HOME_DIR/.config/env/alias.user" "$HOME_DIR/.config/env/.alias.local"

    run_i "$sh" "$WITH" "$LOAD
printf 'VAL=%s\n' \"\${LOCAL_ENV_PROOF:-}\"
"
    check "$sh: starting in a directory with .env loads it" \
        "$(printf '%s\n' "$ERR" | grep -q "^${NOTE}" && printf '%s\n' "$OUT" | grep -qx 'VAL=from-dotenv' && echo 0 || echo 1)" \
        "(out: $(printf '%s' "$OUT" | tr '\n' ' '))"

    run_i "$sh" "$WITHOUT" "$LOAD
cd '$WITH'
printf 'VAL=%s\n' \"\${LOCAL_ENV_PROOF:-}\"
cd '$WITHOUT'
echo LEFT
"
    check "$sh: cd into a directory with .env loads it" \
        "$(printf '%s\n' "$ERR" | grep -q "^${NOTE}" && printf '%s\n' "$OUT" | grep -qx 'VAL=from-dotenv' && echo 0 || echo 1)" \
        "(out: $(printf '%s' "$OUT" | tr '\n' ' '))"
    check "$sh: cd into a directory without .env stays silent" \
        "$([ "$(printf '%s\n' "$ERR" | grep -c "^${NOTE}")" -eq 1 ] && printf '%s\n' "$OUT" | grep -qx LEFT && echo 0 || echo 1)" \
        "(out: $(printf '%s' "$OUT" | tr '\n' ' '))"

    run_i "$sh" "$WITHOUT" "$LOAD
$LOAD
cd '$WITH'
printf 'VAL=%s\n' \"\${LOCAL_ENV_PROOF:-}\"
"
    notes="$(printf '%s\n' "$ERR" | grep -c "^${NOTE}" || true)"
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

# --- venv: activate, stay in subfolders, leave, hands off a manual one --------
PROJ="$T/proj"
mkdir -p "$PROJ/.git" "$PROJ/sub" "$T/mine" "$T/both/.venv" "$T/both/venv"
python3 -m venv --without-pip "$PROJ/.venv"
python3 -m venv --without-pip "$T/mine/own"
printf 'DOTENV_SEES="${VIRTUAL_ENV##*/}"\n' > "$PROJ/.env"
# .venv without pyvenv.cfg is not a venv, so venv/ is the one that counts.
python3 -m venv --without-pip "$T/both/venv"

shells="bash"
command -v zsh >/dev/null 2>&1 && shells="zsh bash"
show='printf "V=%s\n" "${VIRTUAL_ENV:-none}"'

for sh in $shells; do
    run_i "$sh" "$T/without" "$LOAD
cd '$PROJ'; $show; echo \"SEES=\$DOTENV_SEES\"
cd sub; $show
cd '$T/without'; $show
"
    check "$sh: venv activates, stays in a subfolder, deactivates outside" \
        "$([ "$(printf '%s\n' "$OUT" | grep '^V=' | tr '\n' ' ')" = "V=$PROJ/.venv V=$PROJ/.venv V=none " ] && echo 0 || echo 1)" \
        "(out: $(printf '%s' "$OUT" | tr '\n' ' '))"
    check "$sh: .env loads after the venv" "$(printf '%s\n' "$OUT" | grep -qx 'SEES=.venv' && echo 0 || echo 1)"

    run_i "$sh" "$PROJ" "$LOAD
$show
"
    check "$sh: a shell that starts in a project activates its venv" \
        "$(printf '%s\n' "$OUT" | grep -qx "V=$PROJ/.venv" && echo 0 || echo 1)" "(out: $(printf '%s' "$OUT" | tr '\n' ' '))"

    run_i "$sh" "$T/without" "$LOAD
cd '$T/both'; $show
"
    check "$sh: a folder without pyvenv.cfg is passed over" \
        "$(printf '%s\n' "$OUT" | grep -qx "V=$T/both/venv" && echo 0 || echo 1)" "(out: $(printf '%s' "$OUT" | tr '\n' ' '))"

    run_i "$sh" "$T/without" "$LOAD
source '$T/mine/own/bin/activate'
cd '$PROJ'; $show
cd '$T/without'; $show
"
    check "$sh: a venv you activated is left alone" \
        "$([ "$(printf '%s\n' "$OUT" | grep -c "^V=.*/mine/own$")" -eq 2 ] && echo 0 || echo 1)" "(out: $(printf '%s' "$OUT" | tr '\n' ' '))"

    run_i "$sh" "$PROJ" "$LOAD
deactivate; cd sub; $show
"
    check "$sh: after deactivate it stays off inside the project" \
        "$(printf '%s\n' "$OUT" | grep -qx 'V=none' && echo 0 || echo 1)" "(out: $(printf '%s' "$OUT" | tr '\n' ' '))"
done

# --- approval ----------------------------------------------------------------
# The shells here have no terminal, so the prompt is reached by replacing
# _env_has_tty and feeding the answer on stdin.
ASK="$T/ask"
mkdir -p "$ASK"
store="$HOME_DIR/.config/env/autoload.tsv"
show_val="printf 'VAL=%s\\n' \"\${ASKED:-unset}\""
script="$LOAD; cd '$ASK'; $show_val"
tty="$LOAD; _env_has_tty() { true; }; cd '$ASK'; $show_val"
has() { printf '%s\n' "$OUT" | grep -qx "$1"; }
asked() { grep -q 'y/N' "$T/err"; }
for sh in $shells; do
    rm -f "$store"
    printf 'ASKED=one\n' > "$ASK/.env"

    run_i "$sh" "$T/without" "export ENV_AUTOLOAD=0; $script" </dev/null
    check "$sh: with no terminal an unapproved .env is skipped" \
        "$(has 'VAL=unset' && grep -q 'not approved' "$T/err" && [ ! -e "$store" ] && echo 0 || echo 1)"

    run_i "$sh" "$T/without" "export ENV_AUTOLOAD=0; $tty" </dev/null
    check "$sh: a prompt that gets no answer records nothing" \
        "$(has 'VAL=unset' && [ ! -e "$store" ] && echo 0 || echo 1)"

    run_i "$sh" "$T/without" "export ENV_AUTOLOAD=0; $tty" <<< y
    check "$sh: yes at the prompt loads it" "$(asked && has 'VAL=one' && echo 0 || echo 1)" "(out: $OUT)"
    run_i "$sh" "$T/without" "export ENV_AUTOLOAD=0; $tty" <<< n
    check "$sh: a yes is remembered" "$(! asked && has 'VAL=one' && echo 0 || echo 1)" "(out: $OUT)"

    printf 'ASKED=two\n' > "$ASK/.env"
    run_i "$sh" "$T/without" "export ENV_AUTOLOAD=0; $tty" <<< n
    check "$sh: a changed file is asked about again, and no skips it" \
        "$(asked && has 'VAL=unset' && echo 0 || echo 1)" "(out: $OUT)"

    printf 'ASKED=three\n' > "$ASK/.env"
    run_i "$sh" "$T/without" "export ENV_AUTOLOAD=1; $script" </dev/null
    check "$sh: a no holds under ENV_AUTOLOAD=1, even after a change" "$(has 'VAL=unset' && echo 0 || echo 1)" "(out: $OUT)"

    run_i "$sh" "$ASK" "export ENV_AUTOLOAD=0; $LOAD; env-allow; $show_val" </dev/null
    check "$sh: env-allow records a yes and loads" "$(has 'VAL=three' && echo 0 || echo 1)" "(out: $OUT)"
    run_i "$sh" "$T/without" "export ENV_AUTOLOAD=1; $LOAD; env-deny '$ASK'; cd '$ASK'; $show_val" </dev/null
    check "$sh: env-deny records a no" "$(has 'VAL=unset' && echo 0 || echo 1)" "(out: $OUT)"

    rm -f "$store"
    printf 'ENV_AUTOLOAD=1\nASKED=four\n' > "$ASK/.env"
    run_i "$sh" "$T/without" "export ENV_AUTOLOAD=0; $tty; echo AUTO=\$ENV_AUTOLOAD" <<< y
    check "$sh: a project .env cannot switch approval off" "$(has 'AUTO=0' && has 'VAL=four' && echo 0 || echo 1)" "(out: $OUT)"

    rm -f "$store"
    run_i "$sh" "$PROJ" "export ENV_AUTOLOAD=0; $LOAD; env-allow; env-deny; $show" </dev/null
    check "$sh: env-deny deactivates the venv the loader activated" "$(has 'V=none' && echo 0 || echo 1)" "(out: $OUT)"
done

# --- the approval gate under attack, and venv state across shells -------------
EVIL="$T/evil"
mkdir -p "$EVIL"
for sh in $shells; do
    rm -rf "$store" "$EVIL"; mkdir -p "$EVIL/real" "$EVIL/other"
    ln -s "$EVIL/real" "$EVIL/link"
    printf 'ASKED=real\n' > "$EVIL/real/.env"

    run_i "$sh" "$T/without" "export ENV_AUTOLOAD=1; $LOAD; env-deny '$EVIL/real'; cd '$EVIL/link'; $show_val" </dev/null
    check "$sh: a no holds through a symlink" "$(has 'VAL=unset' && echo 0 || echo 1)" "(out: $OUT)"
    if [ -d "$EVIL/REAL" ]; then
        run_i "$sh" "$T/without" "export ENV_AUTOLOAD=1; $LOAD; cd '$EVIL/REAL'; $show_val" </dev/null
        check "$sh: a no holds under another letter case" "$(has 'VAL=unset' && echo 0 || echo 1)" "(out: $OUT)"
    fi

    chmod 000 "$store"
    run_i "$sh" "$T/without" "export ENV_AUTOLOAD=1; $LOAD; env-allow '$EVIL/real'; cd '$EVIL/real'; $show_val" </dev/null
    chmod 600 "$store"
    check "$sh: unreadable answers load nothing and are kept" \
        "$(has 'VAL=unset' && grep -q "$(printf '\tno\t')" "$store" && echo 0 || echo 1)" "(out: $OUT)"

    rm -f "$store"
    forged="$EVIL/$(printf 'x\n/tmp/forged\tsum\tyes')"
    mkdir -p "$forged"; printf 'ASKED=forged\n' > "$forged/.env"
    run_i "$sh" "$forged" "export ENV_AUTOLOAD=0; $LOAD; _env_has_tty() { true; }; env-allow; $show_val" <<< y
    check "$sh: a path with control characters is never recorded or loaded" \
        "$(has 'VAL=unset' && [ ! -e "$store" ] && echo 0 || echo 1)" "(out: $OUT)"

    printf 'auto=1\nASKED=$auto\n' > "$EVIL/other/.env"
    run_i "$sh" "$T/without" "export ENV_AUTOLOAD=0; $LOAD; _env_has_tty() { true; }; cd '$EVIL/other'; echo AUTO=\$ENV_AUTOLOAD" <<< y
    check "$sh: a .env cannot reach the loader's locals" "$(has 'AUTO=0' && echo 0 || echo 1)" "(out: $OUT)"

    rm -f "$store"
    printf 'ASKED=before\n' > "$EVIL/other/.env"
    run_i "$sh" "$T/without" "export ENV_AUTOLOAD=0; $LOAD; _env_has_tty() { printf 'ASKED=after\\n' >> '$EVIL/other/.env'; true; }; _env_sha() { if [ -f '$EVIL/seen' ]; then echo two; else : > '$EVIL/seen'; echo one; fi; }; cd '$EVIL/other'; $show_val" <<< y
    check "$sh: a file that changes during the prompt is not loaded" \
        "$(has 'VAL=unset' && [ ! -e "$store" ] && echo 0 || echo 1)" "(out: $OUT)"
    rm -f "$EVIL/seen"

    run_i "$sh" "$T/without" "export ENV_AUTOLOAD=0; $LOAD; _env_has_tty() { true; }; cd '$EVIL/other'" <<< 'ls -l'
    check "$sh: typed-ahead text is not recorded as no" "$([ ! -e "$store" ] && echo 0 || echo 1)"

    rm -f "$store"
    mkdir -p "$EVIL/loop"; printf 'cd .\nASKED=loop\n' > "$EVIL/loop/.env"
    run_i "$sh" "$T/without" "$LOAD; cd '$EVIL/loop'; $show_val" </dev/null
    check "$sh: a .env that runs cd does not recurse" "$(has 'VAL=loop' && echo 0 || echo 1)" "(rc=$RC out: $OUT)"

    run_i "$sh" "$T/without" "$LOAD; x=\$(cd '$PROJ' && pwd); echo \"X=\$x\"" </dev/null
    check "$sh: a captured cd holds only the path" "$(has "X=$PROJ" && echo 0 || echo 1)" "(out: $OUT)"

    child="$sh -f -i"; [ "$sh" = bash ] && child="bash --noprofile --norc -i"
    run_i "$sh" "$PROJ" "$LOAD
$child -c \"$LOAD; cd '$T/without'; echo CHILD=\\\$(command -v python3)\"" </dev/null
    check "$sh: a child shell leaves the inherited venv on leaving" \
        "$(printf '%s\n' "$OUT" | grep '^CHILD=' | grep -vq '/proj/' && echo 0 || echo 1)" "(out: $OUT)"

    run_i "$sh" "$PROJ" "$LOAD
export PATH=\"/usr/bin:\$PATH\"
$LOAD
echo FIRST=\${PATH%%:*}" </dev/null
    check "$sh: re-sourcing keeps the venv in front of PATH" "$(has "FIRST=$PROJ/.venv/bin" && echo 0 || echo 1)" "(out: $OUT)"

    run_i "$sh" "$PROJ" "$LOAD; env-deny '$EVIL/other'; $show" </dev/null
    check "$sh: denying another directory keeps this venv" "$(has "V=$PROJ/.venv" && echo 0 || echo 1)" "(out: $OUT)"

    run_i "$sh" "$PROJ" "$LOAD; export WORK='$T'; go_project proj 0 >/dev/null; go_project proj 0 >/dev/null; $show" </dev/null
    check "$sh: go_project to the same project keeps its venv" "$(has "V=$PROJ/.venv" && echo 0 || echo 1)" "(out: $OUT)"
    rm -f "$store"
done

# --- setup: the rc block ------------------------------------------------------
rc="$T/rc"
printf 'x=1\n\n# >>> env (setup-env.sh) >>>\n[ -f "/e/env.sh" ] && source "/e/env.sh"\n# <<< env (setup-env.sh) <<<\n' > "$rc"
add() { HOME="$HOME_DIR" ASSUME_YES=1 bash -c 'source "$BU/lib/common.bash"; ASSUME_YES=1; rc_add_autoload "$1"' _ "$rc" >/dev/null 2>&1; }
add; add
check "setup adds ENV_AUTOLOAD=1 once, above the source line" \
    "$([ "$(grep -c '^ENV_AUTOLOAD=1$' "$rc")" -eq 1 ] && grep -A1 '^# >>> env' "$rc" | grep -qx 'ENV_AUTOLOAD=1' && echo 0 || echo 1)"
sed 's/^ENV_AUTOLOAD=1$/ENV_AUTOLOAD=0/' "$rc" > "$rc.new" && mv "$rc.new" "$rc"
add
check "setup keeps a value you set" \
    "$(grep -qx 'ENV_AUTOLOAD=0' "$rc" && ! grep -qx 'ENV_AUTOLOAD=1' "$rc" && echo 0 || echo 1)"

sed '/^ENV_AUTOLOAD=/d' "$rc" > "$rc.new" && mv "$rc.new" "$rc"
printf 'typeset -x ENV_AUTOLOAD=0\n' > "$rc.local"
add
check "setup leaves a value set in the .local file" "$(! grep -q '^ENV_AUTOLOAD=' "$rc" && echo 0 || echo 1)"

echo
echo "passed: $pass   failed: $fail"
[ "$fail" -eq 0 ]
