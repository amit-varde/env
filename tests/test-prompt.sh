#!/usr/bin/env bash
# -----------------------------------------------------------------------------
# File: env/tests/test-prompt.sh
# Description: the prompt colors are escaped so the line editor still counts
# -----------------------------------------------------------------------------
# An unguarded color escape in PS1 does not fail. The shell starts, draws a
# prompt that looks perfect, and then mis-counts the cursor column -- so the
# first command line long enough to wrap overwrites itself, backspace eats the
# prompt, and nothing on screen points at the cause. That is the whole risk of
# colouring a prompt, and the reason the two shells are handled differently:
#
#   zsh   %F{3}...%f           zsh emits the escape and knows its width is zero
#   bash  \[\e[0;33m\]...\[\e[0m\]   \[ \] is what marks it zero-width
#
# So this checks, in order:
#
#   1. the default prompt string, byte for byte, in both dialects rendered from
#      BOTH interpreters -- zsh and bash disagree about some parameter
#      expansions, and a prompt that differs by shell is a bug nobody would see
#   2. every bash \[ has a matching \], and no escape sits outside a pair
#   3. the zsh string carries no raw escape byte and no %{ %} to mis-pair
#   4. zsh's own prompt expansion produces the colors and the plain text
#   5. the guard-stripping logic itself, on every bash including 3.2, then
#      bash's own ${PS1@P} where the bash running this is new enough. ${x@P}
#      DISCARDS \[ and \], so it can show that the decoder consumed them and
#      emitted the colour, but never where they were: groups 2 and 6 do that
#   6. a REAL interactive shell through a pty -- the only proof that bash 3.2,
#      which macOS still ships, consumes the \[ \] guards rather than printing
#      them
#   7. a bad colour name leaves a usable, silent prompt; the settings behave
#   8. change_prompt still works, in bash as well as zsh
#   9. bin/env-prompt validates before it writes, and never writes twice
#
# Usage: tests/test-prompt.sh
# Exit:  0 all checks passed, 1 a check failed
# -----------------------------------------------------------------------------
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# env.sh exports BU into every configured shell, so without pinning it a
# developer running the tests from their own shell would test ANOTHER checkout.
export BU="$REPO"

# The engine reads these, and a developer running the tests has them set for
# real. Clear them so the defaults under test are the defaults.
unset ENV_PROMPT ENV_PROMPT_COLOR_USER ENV_PROMPT_COLOR_HOST ENV_PROMPT_COLOR_PATH
unset ENV_PROMPT_COLOR_SEP ENV_PROMPT_COLOR_PREFIX ENV_PROMPT_SEPARATOR
unset ENV_PROMPT_PATH_STYLE ENV_PROMPT_SUFFIX ENV_PROMPT_PREFIX
unset NO_COLOR
# Pinned, because the engine drops every colour when TERM is dumb or empty, and
# a CI runner often has no TERM at all.
export TERM=xterm

TMP_BASE="${TMPDIR:-/tmp}"; TMP_BASE="${TMP_BASE%/}"
T="$(mktemp -d "$TMP_BASE/prompt-test.XXXXXX")" || { echo "cannot create a temp dir" >&2; exit 1; }
[ -n "$T" ] && [ -d "$T" ] || { echo "cannot create a temp dir" >&2; exit 1; }
trap 'chmod -R u+w "$T" 2>/dev/null; rm -rf "$T"' EXIT

pass=0; fail=0
check() {
    if [ "$2" -eq 0 ]; then echo "  ok   $1"; pass=$((pass + 1)); else echo "  FAIL $1 ${3:-}"; fail=$((fail + 1)); fi
}
eq() { # label want got
    if [ "$2" = "$3" ]; then check "$1" 0; else check "$1" 1 "(want [$2] got [$3])"; fi
}

[ -f "$REPO/lib/init-prompt.bash" ] || { echo "no lib/init-prompt.bash at $REPO"; exit 1; }

HAVE_ZSH=0; command -v zsh >/dev/null 2>&1 && HAVE_ZSH=1
HAVE_EXPECT=0; command -v expect >/dev/null 2>&1 && HAVE_EXPECT=1
if [ "$HAVE_ZSH" -eq 0 ]; then
    if [ -n "${CI:-}" ]; then
        # zsh is half of what this file is about: its escaping is a different
        # mechanism from bash's, so skipping it in CI would make a green build
        # mean very little here.
        check "zsh is installed (required when CI is set)" 1 "(install zsh in the workflow)"
    else
        echo "  skip zsh not installed (set CI=1 to make this a failure instead)"
    fi
fi
if [ "$HAVE_EXPECT" -eq 0 ]; then
    if [ -n "${CI:-}" ]; then
        check "expect is installed (required when CI is set)" 1 "(install expect in the workflow)"
    else
        echo "  skip expect not installed (set CI=1 to make this a failure instead)"
    fi
fi

# A renderer we can run under either interpreter. The engine keeps its result in
# _EP_PS1 rather than printing it, because command substitution forks and the
# engine runs on every shell start.
cat > "$T/render.sh" <<'EOF'
. "$BU/lib/init-prompt.bash"
env_prompt_render "$1" "${2-}"
printf '%s' "$_EP_PS1"
EOF

# r SHELL DIALECT [VAR=VALUE ...] -> the rendered string on stdout
r() {
    local sh="$1" dialect="$2"
    shift 2
    case "$sh" in
        bash) env "$@" bash --noprofile --norc "$T/render.sh" "$dialect" ;;
        zsh)  env "$@" zsh -f "$T/render.sh" "$dialect" ;;
    esac
}
# rp SHELL DIALECT PREFIX -> rendered with a project prefix
rp() {
    case "$1" in
        bash) bash --noprofile --norc "$T/render.sh" "$2" "$3" ;;
        zsh)  zsh -f "$T/render.sh" "$2" "$3" ;;
    esac
}
strip_sgr() { sed 's/'"$(printf '\033')"'\[[0-9;]*m//g'; }

SOH="$(printf '\001')"; STX="$(printf '\002')"; ESC="$(printf '\033')"
# When bash expands a prompt it turns \[ into \001 and \] into \002, marking
# the region between them as one readline does NOT count. Each region has to be
# removed WHOLE: deleting just the two marker bytes leaves every escape sitting
# in the string, so a grep for ESC then always matches and asserts nothing.
strip_guards() { sed "s/${SOH}[^${STX}]*${STX}//g"; }

WANT_BASH='\[\e[0;33m\]\u\[\e[0m\]\[\e[0;32m\]@\h\[\e[0m\] : \[\e[0;37m\]\W\[\e[0m\] : '
WANT_ZSH='%F{3}%n%f%F{2}@%m%f : %F{7}%1~%f : '

# --- 1. the default strings, both dialects, from both interpreters ------------
echo "1. the default prompt string"
eq "bash dialect, rendered by bash" "$WANT_BASH" "$(r bash bash)"
eq "zsh dialect, rendered by bash"  "$WANT_ZSH"  "$(r bash zsh)"
if [ "$HAVE_ZSH" -eq 1 ]; then
    # Rendered from the OTHER interpreter. ${x//\\/\\\\} doubles a backslash in
    # zsh but not in bash when the pattern comes from a variable, so a prompt
    # that depends on which shell built it is exactly the bug to catch here.
    eq "bash dialect, rendered by zsh" "$WANT_BASH" "$(r zsh bash)"
    eq "zsh dialect, rendered by zsh"  "$WANT_ZSH"  "$(r zsh zsh)"
fi

# --- 2. bash structure: every escape inside a \[ \] pair ---------------------
echo "2. the bash guards"
PS1B="$(r bash bash)"
nopen="$(printf '%s' "$PS1B" | grep -o '\\\[' | wc -l | tr -d ' ')"
nclose="$(printf '%s' "$PS1B" | grep -o '\\\]' | wc -l | tr -d ' ')"
eq "every \\[ has a matching \\]" "$nopen" "$nclose"
check "there is at least one guarded region" "$([ "$nopen" -ge 1 ] && echo 0 || echo 1)"
# Strip every guarded region; what is left is what the terminal counts.
rest="$(printf '%s' "$PS1B" | sed 's/\\\[[^]]*\\\]//g')"
eq "nothing but plain prompt text outside the guards" '\u@\h : \W : ' "$rest"
check "no escape survives outside a guard" \
    "$(printf '%s' "$rest" | grep -q '\\e' && echo 1 || echo 0)"
check "no SGR survives outside a guard" \
    "$(printf '%s' "$rest" | grep -qE '\[[0-9;]*m' && echo 1 || echo 0)"

# --- 3. zsh structure: prompt escapes only, nothing to mis-pair ---------------
echo "3. the zsh escapes"
PS1Z="$(r bash zsh)"
check "uses %F{...}" "$(printf '%s' "$PS1Z" | grep -q '%F{' && echo 0 || echo 1)"
check "closes with %f"  "$(printf '%s' "$PS1Z" | grep -q '%f' && echo 0 || echo 1)"
# A raw escape would need %{ %} around it, and one missing brace breaks line
# editing for the whole session. Using %F{} means there is no pair to miss.
check "carries no raw escape byte" \
    "$(printf '%s' "$PS1Z" | LC_ALL=C grep -q "$(printf '\033')" && echo 1 || echo 0)"
check "carries no %{ to mis-pair" \
    "$(printf '%s' "$PS1Z" | grep -q '%{' && echo 1 || echo 0)"

# --- 4. zsh's own prompt expansion -------------------------------------------
if [ "$HAVE_ZSH" -eq 1 ]; then
    echo "4. zsh expands it"
    got="$(cd "$T" && zsh -f -c '. "$BU/lib/init-prompt.bash"
        env_prompt_render zsh
        p="$_EP_PS1"
        print -rn -- "${(%)p}"')"
    want_plain="$(zsh -f -c 'print -rn -- "${(%):-%n}"')@$(zsh -f -c 'print -rn -- "${(%):-%m}"')"
    want_plain="$want_plain : $(basename "$T") : "
    eq "the visible text is right" "$want_plain" "$(printf '%s' "$got" | strip_sgr)"
    check "the user segment is coloured" \
        "$(printf '%s' "$got" | LC_ALL=C grep -q "$(printf '\033')\[33m" && echo 0 || echo 1)"
    check "no literal %n leaked through" \
        "$(printf '%s' "$got" | grep -q '%n' && echo 1 || echo 0)"
fi

# --- 5. bash's ${PS1@P}, where this bash is new enough -----------------------
# Two halves, deliberately. The first runs on EVERY bash, 3.2 included: it
# feeds strip_guards a string shaped exactly as ${PS1@P} produces one and
# checks the ASSERTION LOGIC. Without it, the only exercise of that logic sits
# behind a bash 4.4 gate -- so it skips on macOS and on every 3.2 machine, and
# a version of this group that asserted nothing at all stayed green locally and
# failed only on the Linux runner. That is exactly what happened once.
echo "5. bash expands it"
synth="$WANT_BASH"
synth="${synth//\\[/$SOH}"
synth="${synth//\\]/$STX}"
synth="${synth//\\e/$ESC}"
check "the guard stripper leaves no escape outside a region" \
    "$(printf '%s' "$synth" | strip_guards | LC_ALL=C grep -q "$ESC" && echo 1 || echo 0)"
eq "and leaves exactly the plain prompt text" \
    '\u@\h : \W : ' "$(printf '%s' "$synth" | strip_guards)"

if [ "${BASH_VERSINFO[0]}" -gt 4 ] || { [ "${BASH_VERSINFO[0]}" -eq 4 ] && [ "${BASH_VERSINFO[1]}" -ge 4 ]; }; then
    PS1="$PS1B"
    exp="${PS1@P}"
    # ${x@P} runs the prompt decoder but DROPS \[ and \] instead of turning
    # them into \001 \002, so it cannot show where the guards are -- there is
    # nothing left to find. Group 2 checks that on the raw string and group 6
    # proves a real shell consumes them. tr -d keeps this honest on any bash
    # that does emit the markers.
    vis="$(printf '%s' "$exp" | LC_ALL=C tr -d '\001\002' | strip_sgr)"
    eq "the visible text is right" \
        "$(id -un)@$(hostname -s 2>/dev/null || hostname) : $(basename "$PWD") : " \
        "$vis"
    check "the decoder really emitted the colour" \
        "$(printf '%s' "$exp" | LC_ALL=C grep -q "$ESC\[0;33m" && echo 0 || echo 1)"
    check "and consumed the guards, leaving no literal \\[" \
        "$(printf '%s' "$exp" | grep -qF '\[' && echo 1 || echo 0)"
else
    echo "  skip \${PS1@P} needs bash 4.4+ (this is ${BASH_VERSION}); group 6 covers 3.2"
fi

# --- 6. a real interactive shell, through a pty ------------------------------
# The one check that proves bash CONSUMES \[ and \], rather than drawing them.
# With readline off (+o emacs) there is no redraw, so the prompt bytes arrive
# exactly as the shell emitted them.
if [ "$HAVE_EXPECT" -eq 1 ]; then
    echo "6. a real interactive shell"
    ( cd "$T" || exit 1
      PS1X="$PS1B" expect -f - >"$T/pty.bash" 2>&1 <<'EOF'
set timeout 15
spawn -noecho env TERM=xterm BASH_SILENCE_DEPRECATION_WARNING=1 PS1=$env(PS1X) \
      bash --noprofile --norc -i +o emacs
send "exit\r"
expect eof
EOF
    )
    raw="$(tr -d '\r' < "$T/pty.bash")"
    for lit in '\[' '\]' '\u' '\h' '\W' '\e'; do
        check "bash printed no literal $lit" \
            "$(printf '%s' "$raw" | grep -qF -- "$lit" && echo 1 || echo 0)"
    done
    check "the prompt really was coloured" \
        "$(printf '%s' "$raw" | LC_ALL=C grep -q "$(printf '\033')\[0;33m" && echo 0 || echo 1)"
    check "the user and host are in it" \
        "$(printf '%s' "$raw" | strip_sgr | grep -q "$(id -un)@" && echo 0 || echo 1)"

    if [ "$HAVE_ZSH" -eq 1 ]; then
        # zsh -f skips .zshrc too, so there is no way to inject PS1 on the
        # command line: give it a ZDOTDIR of our own instead.
        mkdir -p "$T/zdot"
        printf 'PS1=%s\n' "'$PS1Z'" > "$T/zdot/.zshrc"
        ( cd "$T" || exit 1
          expect -f - >"$T/pty.zsh" 2>&1 <<EOF
set timeout 15
spawn -noecho env TERM=xterm ZDOTDIR=$T/zdot zsh -i
send "exit\r"
expect eof
EOF
        )
        zraw="$(tr -d '\r' < "$T/pty.zsh")"
        check "zsh printed no literal %F{" \
            "$(printf '%s' "$zraw" | grep -qF '%F{' && echo 1 || echo 0)"
        check "zsh printed no literal %n" \
            "$(printf '%s' "$zraw" | grep -qF '%n' && echo 1 || echo 0)"
        check "the zsh prompt really was coloured" \
            "$(printf '%s' "$zraw" | LC_ALL=C grep -q "$(printf '\033')\[33m" && echo 0 || echo 1)"
    fi
fi

# --- 7. the settings, and a bad value ----------------------------------------
echo "7. the settings"
# A typo must never cost anyone a working terminal, and it must be SILENT:
# tests/test-env-load.sh fails the build on any stderr during a clean load.
out="$(r bash bash ENV_PROMPT_COLOR_USER=purpel 2>"$T/err")"
eq "an unknown colour renders that part uncoloured" \
    '\u\[\e[0;32m\]@\h\[\e[0m\] : \[\e[0;37m\]\W\[\e[0m\] : ' "$out"
check "and says nothing at all about it" \
    "$([ -s "$T/err" ] && echo 1 || echo 0)" "($(tr '\n' ' ' < "$T/err"))"
check "an uppercase colour name is not accepted" \
    "$(r bash bash ENV_PROMPT_COLOR_USER=RED | grep -q '0;31' && echo 1 || echo 0)"
check "bred is bold red in bash" \
    "$(r bash bash ENV_PROMPT_COLOR_USER=bred | grep -q '1;31' && echo 0 || echo 1)"
check "bred is bold red in zsh" \
    "$(r bash zsh ENV_PROMPT_COLOR_USER=bred | grep -qF '%B%F{1}' && echo 0 || echo 1)"
check "bright-red is the same as bred" \
    "$(r bash bash ENV_PROMPT_COLOR_USER=bright-red | grep -q '1;31' && echo 0 || echo 1)"
check "208 is a 256-colour index in bash" \
    "$(r bash bash ENV_PROMPT_COLOR_PATH=208 | grep -q '0;38;5;208' && echo 0 || echo 1)"
check "208 is a 256-colour index in zsh" \
    "$(r bash zsh ENV_PROMPT_COLOR_PATH=208 | grep -qF '%F{208}' && echo 0 || echo 1)"
for badnum in 256 -1 08x; do
    check "$badnum is not a colour" \
        "$(r bash bash "ENV_PROMPT_COLOR_PATH=$badnum" | grep -q '38;5' && echo 1 || echo 0)"
done
# ${VAR- : } not ${VAR:- : }, so choosing an empty separator actually works.
eq "an empty separator is honoured" \
    '\[\e[0;33m\]\u\[\e[0m\]\[\e[0;32m\]@\h\[\e[0m\]\[\e[0;37m\]\W\[\e[0m\]' \
    "$(r bash bash ENV_PROMPT_SEPARATOR=)"
check "a backslash in the separator is doubled for bash" \
    "$(r bash bash 'ENV_PROMPT_SEPARATOR=\u ' | grep -qF '\\u' && echo 0 || echo 1)"
check "a percent in the separator is doubled for zsh" \
    "$(r bash zsh 'ENV_PROMPT_SEPARATOR= %n ' | grep -qF '%%n' && echo 0 || echo 1)"
if [ "$HAVE_ZSH" -eq 1 ]; then
    eq "and the two interpreters agree about that" \
        "$(r bash bash 'ENV_PROMPT_SEPARATOR=\u ')" "$(r zsh bash 'ENV_PROMPT_SEPARATOR=\u ')"
fi
check "style=full is the whole path in bash" \
    "$(r bash bash ENV_PROMPT_PATH_STYLE=full | grep -qF '\w' && echo 0 || echo 1)"
check "style=full is the whole path in zsh" \
    "$(r bash zsh ENV_PROMPT_PATH_STYLE=full | grep -qF '%~' && echo 0 || echo 1)"
check "an unknown style falls back to short" \
    "$(r bash bash ENV_PROMPT_PATH_STYLE=sideways | grep -qF '\W' && echo 0 || echo 1)"
check "a suffix is appended" \
    "$(r bash bash 'ENV_PROMPT_SUFFIX=$ ' | grep -qF '$ ' && echo 0 || echo 1)"
check "NO_COLOR keeps the layout and drops the colour" \
    "$([ "$(r bash bash NO_COLOR=1)" = '\u@\h : \W : ' ] && echo 0 || echo 1)"
check "TERM=dumb does the same" \
    "$([ "$(r bash bash TERM=dumb)" = '\u@\h : \W : ' ] && echo 0 || echo 1)"

# PS1 must survive an off switch, a script, and a second source of env.sh.
got="$(env ENV_PROMPT=off bash --noprofile --norc -i -c \
    'PS1=ORIGINAL; . "$BU/lib/init-prompt.bash"; printf "%s" "$PS1"' 2>/dev/null)"
eq "ENV_PROMPT=off leaves PS1 alone" "ORIGINAL" "$got"
got="$(bash --noprofile --norc -c \
    'PS1=ORIGINAL; . "$BU/lib/init-prompt.bash"; printf "%s" "$PS1"' 2>/dev/null)"
eq "a non-interactive shell keeps its PS1" "ORIGINAL" "$got"
got="$(bash --noprofile --norc -i -c \
    '. "$BU/env.sh" >/dev/null 2>&1; a="$PS1"; . "$BU/env.sh" >/dev/null 2>&1
     [ "$a" = "$PS1" ] && printf same || printf differs' 2>/dev/null)"
eq "sourcing env.sh twice is idempotent" "same" "$got"
# The bug this replaces: an exported zsh PROMPT turned up in a bash child as a
# literal %n@%m.
got="$(bash --noprofile --norc -i -c \
    '. "$BU/env.sh" >/dev/null 2>&1; bash -c "printf %s \"\${PS1-unset}\""' 2>/dev/null)"
eq "PS1 is not exported to children" "unset" "$got"

# --- 8. change_prompt --------------------------------------------------------
echo "8. change_prompt"
cp="$T/cp.sh"
cat > "$cp" <<'EOF'
. "$BU/lib/init-prompt.bash"
. "$BU/lib/init-terminal.bash"
change_prompt ${1+"$1"}
printf '%s' "$PS1"
EOF
check "it is defined under bash at all (it never used to be)" \
    "$(bash --noprofile --norc -i -c '. "$BU/lib/init-prompt.bash"
        . "$BU/lib/init-terminal.bash"; typeset -f change_prompt >/dev/null' 2>/dev/null \
        && echo 0 || echo 1)"
got="$(bash --noprofile --norc -i "$cp" myproj 2>/dev/null)"
check "bash: the prefix is there and coloured" \
    "$(printf '%s' "$got" | grep -qF '(myproj)' && printf '%s' "$got" | grep -q '0;36' && echo 0 || echo 1)" \
    "(got [$got])"
got="$(env PROJECT_NAME=demo bash --noprofile --norc -i "$cp" 2>/dev/null)"
check "bash: no argument uses PROJECT_NAME" \
    "$(printf '%s' "$got" | grep -qF '(demo)' && echo 0 || echo 1)" "(got [$got])"
got="$(bash --noprofile --norc -i "$cp" 2>/dev/null)"
check "bash: no PROJECT_NAME still says NONE, as it always did" \
    "$(printf '%s' "$got" | grep -qF '(NONE)' && echo 0 || echo 1)" "(got [$got])"
if [ "$HAVE_ZSH" -eq 1 ]; then
    got="$(zsh -f -i "$cp" myproj 2>/dev/null)"
    check "zsh: the prefix is there and coloured" \
        "$(printf '%s' "$got" | grep -qF '%F{6}(myproj)%f' && echo 0 || echo 1)" "(got [$got])"
    # A project name with a % in it must not become a prompt escape.
    got="$(env 'PROJECT_NAME=100% done' zsh -f -i "$cp" 2>/dev/null)"
    check "zsh: a % in the project name is escaped" \
        "$(printf '%s' "$got" | grep -qF '(100%% done)' && echo 0 || echo 1)" "(got [$got])"
fi
# With no engine at all -- a partial checkout -- it must still set something.
cat > "$T/cp-bare.sh" <<'EOF'
. "$BU/lib/init-terminal.bash"
change_prompt solo
printf '%s' "$PS1"
EOF
got="$(bash --noprofile --norc -i "$T/cp-bare.sh" 2>/dev/null)"
check "with no engine present it still sets a prompt" \
    "$([ -n "$got" ] && printf '%s' "$got" | grep -qF '(solo)' && echo 0 || echo 1)" "(got [$got])"
check "go_project still calls it" \
    "$(grep -q 'change_prompt' "$REPO/lib/init-go-projects.bash" && echo 0 || echo 1)" \
    "(lib/init-go-projects.bash stopped calling change_prompt)"

# --- 9. bin/env-prompt -------------------------------------------------------
echo "9. bin/env-prompt"
# A throwaway BU, so the developer's own .env.host is never touched.
B="$T/bu"
mkdir -p "$B/lib" "$B/bin"
cp "$REPO/env.sh" "$B/" && cp "$REPO"/lib/*.bash "$B/lib/" \
    && cp "$REPO/alias" "$B/" 2>/dev/null
cp "$REPO/bin/env-prompt" "$B/bin/" && chmod 755 "$B/bin/env-prompt"
EP="$B/bin/env-prompt"
run() { env BU="$B" TERM=xterm "$EP" "$@" >"$T/out" 2>&1; echo "$?"; }

eq "--help exits 0"                "0" "$(run --help)"
check "--help prints the header"   "$(grep -q 'DESCRIPTION' "$T/out" && echo 0 || echo 1)"
eq "--show with nothing set"       "0" "$(run --show)"
check "--show names both shells"   "$(grep -q 'bash' "$T/out" && grep -q 'zsh' "$T/out" && echo 0 || echo 1)"
eq "--list-colors exits 0"         "0" "$(run --list-colors)"
for tok in yellow bred bright-red default 0-255; do
    check "--list-colors lists $tok" "$(grep -qF "$tok" "$T/out" && echo 0 || echo 1)"
done
eq "--preview exits 0"             "0" "$(run --preview bash)"
check "--preview draws real colour" \
    "$(LC_ALL=C grep -q "$(printf '\033')" "$T/out" && echo 0 || echo 1)"
for lit in '\[' '\]' '\u' '\h'; do
    check "--preview shows no literal $lit" \
        "$(grep -qF -- "$lit" "$T/out" && echo 1 || echo 0)"
done
eq "an unknown option is a usage error" "1" "$(run --bogus)"
eq "two modes at once is a usage error" "1" "$(run --show --set user=red)"
eq "a live bad value makes --show exit 2" "2" \
    "$(env BU="$B" TERM=xterm ENV_PROMPT_COLOR_USER=nope "$EP" --show >"$T/out" 2>&1; echo $?)"

# Creating .env.host would stop setup-env.sh --only host from ever writing the
# paths, so it has to be asked for.
eq "--set refuses to create .env.host"  "1" "$(run --set user=red)"
check "and really did not create it"    "$([ -f "$B/.env.host" ] && echo 1 || echo 0)"
check "it says how to fix it"            "$(grep -q 'only host' "$T/out" && echo 0 || echo 1)"
eq "-y creates it"                      "0" "$(run -y --set user=red)"
check "the file records the missing paths" \
    "$(grep -q 'WORK' "$B/.env.host" && echo 0 || echo 1)"
check "and the colour landed"            "$(grep -q 'ENV_PROMPT_COLOR_USER.*:-red' "$B/.env.host" && echo 0 || echo 1)"
eq "a second identical --set changes nothing" "0" "$(run --set user=red)"
check "and reports it as unchanged"      "$(grep -q 'unchanged' "$T/out" && echo 0 || echo 1)"
check "and leaves no backup behind"      "$(ls "$B"/.env.host.bak-* >/dev/null 2>&1 && echo 1 || echo 0)"
eq "a different --set is applied"        "0" "$(run --set host=bgreen)"
check "which does leave a backup"        "$(ls "$B"/.env.host.bak-* >/dev/null 2>&1 && echo 0 || echo 1)"
check "and keeps the colour set before"  "$(grep -q 'ENV_PROMPT_COLOR_USER.*:-red' "$B/.env.host" && echo 0 || echo 1)"

cp "$B/.env.host" "$T/before"
eq "a bad colour exits 2"                "2" "$(run --set user=purpel)"
check "and changed nothing at all"       "$(cmp -s "$T/before" "$B/.env.host" && echo 0 || echo 1)"
eq "a bad style exits 2"                 "2" "$(run --set style=sideways)"
check "and changed nothing at all"       "$(cmp -s "$T/before" "$B/.env.host" && echo 0 || echo 1)"
eq "a bad on/off exits 2"                "2" "$(run --set ENV_PROMPT=maybe)"
eq "an unknown key is a usage error"     "1" "$(run --set colour=red)"
# A separator is re-read by a shell from .env.host, so it must not be able to
# carry a command.
eq "a separator with \$( ) exits 2"       "2" "$(run --set 'separator=a$(touch '"$B"'/pwned)b')"
check "and ran nothing"                  "$([ -e "$B/pwned" ] && echo 1 || echo 0)"
check "and changed nothing at all"       "$(cmp -s "$T/before" "$B/.env.host" && echo 0 || echo 1)"
eq "a separator with a backtick exits 2" "2" "$(run --set 'separator=a`id`b')"

# One multi-setting write, then prove a real shell picks it up.
eq "several settings at once"            "0" "$(run --set user=cyan path=bmagenta style=full)"
got="$(env BU="$B" TERM=xterm bash --noprofile --norc -i -c \
    '. "$BU/env.sh" >/dev/null 2>&1; printf "%s" "$PS1"' 2>/dev/null)"
check "a real bash shell uses them" \
    "$(printf '%s' "$got" | grep -q '0;36' && printf '%s' "$got" | grep -q '1;35' \
       && printf '%s' "$got" | grep -qF '\w' && echo 0 || echo 1)" "(got [$got])"
eq "off is accepted as a bare word"      "0" "$(run --set off)"
check "and written as off"               "$(grep -q 'ENV_PROMPT="${ENV_PROMPT:-off}"' "$B/.env.host" && echo 0 || echo 1)"
got="$(env BU="$B" TERM=xterm bash --noprofile --norc -i -c \
    'PS1=ORIGINAL; . "$BU/env.sh" >/dev/null 2>&1; printf "%s" "$PS1"' 2>/dev/null)"
eq "and a real shell then keeps its own prompt" "ORIGINAL" "$got"

# The command's built-in defaults must be the engine's defaults.
eq "the command agrees with the engine about the defaults" \
    "$WANT_BASH" \
    "$(env BU="$B" TERM=xterm "$EP" --set on >/dev/null 2>&1
       rm -f "$B/.env.host" "$B"/.env.host.bak-*
       r bash bash)"

echo
echo "passed: $pass   failed: $fail"
[ "$fail" -eq 0 ]
