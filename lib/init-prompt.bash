#!/usr/bin/env bash
# =============================================================================
# File:        lib/init-prompt.bash
# =============================================================================
#
# DESCRIPTION: The interactive prompt -- colors and layout, bash and zsh.
#   Sourced by env.sh through its lib/init-*.bash glob, after .env.host, so the
#   ENV_PROMPT_* settings below are already in scope. PS1 is built in place out
#   of nothing but shell builtins: no cache file, no generated artifact, no
#   subprocess, and no $( ), ${ } or backtick left inside the finished prompt
#   string -- so drawing a prompt costs nothing and a directory named
#   `$(rm -rf ~)` can never run.
#
#   WHY THE TWO SHELLS GET DIFFERENT STRINGS. An escape the shell does not know
#   is non-printing does not fail loudly. The shell starts fine, then mis-counts
#   the cursor column, and the first long command line the user types overwrites
#   itself -- with nothing on screen pointing at the prompt. Each shell avoids
#   that its own way and there is no spelling that serves both:
#
#     zsh    %F{3}TEXT%f
#            zsh emits the escape itself and knows its width is zero by
#            construction, so there is no %{ %} pair for this file to get wrong.
#            Raw ANSI in %{ %} would work right up until one brace went missing,
#            and zsh does not expand \e in PS1 anyway.
#
#     bash   \[\e[0;33m\]TEXT\[\e[0m\]
#            bash has no symbolic colors, so the escape is raw and the \[ \]
#            pair is the only thing marking it zero-width.
#
#   lib/term-colors.bash is deliberately NOT used here. Its values are raw
#   escapes with no prompt guards ($'\033[0;33m'), so dropped into PS1 they make
#   readline believe the prompt is five characters wider than it is. What this
#   file reuses is its NAMES: `red` here is RED there, `bred` is BRED, and the
#   bright arms emit 1;3N so a prompt color and the same-named color in `warn`
#   output are byte for byte the same. bin/env-prompt may use those values
#   freely -- it writes to stdout, where there is no line editor to confuse.
#
#   A BAD VALUE NEVER BREAKS A SHELL. An unknown color name renders uncolored
#   and this file stays completely silent: it runs at every shell start, so a
#   typo in .env.host must never cost anyone a working terminal, and
#   tests/test-env-load.sh fails on any stderr during a clean load.
#   `env-prompt --show` is the loud half, and names anything being ignored.
#
# FUNCTIONS:
#   env_prompt_index NAME             color token -> _EP_IDX, _EP_BOLD, _EP_OK
#   env_prompt_wrap DIALECT NAME TEXT TEXT in NAME's color -> _EP_OUT
#   env_prompt_render DIALECT [PFX]   the whole prompt string -> _EP_PS1 (pure)
#   env_prompt_dialect                zsh or bash -> _EP_DIALECT
#   env_prompt_apply [PREFIX]         set PS1 here (the only one with an effect)
#
#   Results come back in _EP_* globals rather than on stdout, because command
#   substitution forks a process and this runs on every single shell start.
#
# SETTINGS: export these in .env.host; `env-prompt --set` writes them for you.
#   ENV_PROMPT               on | off                       (default on)
#   ENV_PROMPT_COLOR_USER    color token                    (default yellow)
#   ENV_PROMPT_COLOR_HOST    color token, covers the @       (default green)
#   ENV_PROMPT_COLOR_PATH    color token                    (default white)
#   ENV_PROMPT_COLOR_SEP     color token                    (default default)
#   ENV_PROMPT_COLOR_PREFIX  color token for (project)       (default cyan)
#   ENV_PROMPT_SEPARATOR     any text; empty is honoured     (default " : ")
#   ENV_PROMPT_PATH_STYLE    short | full                   (default short)
#   ENV_PROMPT_SUFFIX        any text                       (default empty)
#   ENV_PROMPT_PREFIX        project prefix; change_prompt sets this
#
#   Color tokens, lowercase only:
#     black red green yellow blue magenta cyan white
#     bblack .. bwhite, and bright-<name> / bold-<name>, for the bright forms
#     default, none, off                   no color at all
#     any integer 0-255                    256-color terminals
#   Lowercase only because bash 3.2, which macOS still ships, has neither
#   ${x,,} nor typeset -l, and a sixteen-name [Rr][Ee][Dd] table is worse than
#   the rule. env-prompt --set lowercases for you.
#
#   NO_COLOR, or TERM of `dumb` or empty, keeps the layout and drops every
#   color. TERM=dumb does not stop zsh emitting %F on its own, so it is asked
#   about explicitly.
#
# USAGE:
#   Nothing to do -- env.sh sources this file. To change the prompt:
#     env-prompt --list-colors
#     env-prompt --set user=red path=cyan
#   then open a new shell, or `so`. To switch it off: ENV_PROMPT=off.
#
# =============================================================================

# env_prompt_index NAME -> _EP_IDX (0-255, or empty meaning no color),
#                          _EP_BOLD (0|1), _EP_OK (1 known, 0 not)
# _EP_OK=0 is not an error here. The segment renders uncolored and nothing is
# printed, because this runs at every shell start; bin/env-prompt --show is
# where an unknown name gets reported.
# shellcheck disable=SC2034  # _EP_IDX, _EP_BOLD and _EP_OK are read by callers
env_prompt_index() {
    _EP_IDX=""
    _EP_BOLD=0
    _EP_OK=1
    case "${1:-}" in
        black)   _EP_IDX=0 ;;
        red)     _EP_IDX=1 ;;
        green)   _EP_IDX=2 ;;
        yellow)  _EP_IDX=3 ;;
        blue)    _EP_IDX=4 ;;
        magenta) _EP_IDX=5 ;;
        cyan)    _EP_IDX=6 ;;
        white)   _EP_IDX=7 ;;
        bblack|bright-black|bold-black)       _EP_IDX=0; _EP_BOLD=1 ;;
        bred|bright-red|bold-red)             _EP_IDX=1; _EP_BOLD=1 ;;
        bgreen|bright-green|bold-green)       _EP_IDX=2; _EP_BOLD=1 ;;
        byellow|bright-yellow|bold-yellow)    _EP_IDX=3; _EP_BOLD=1 ;;
        bblue|bright-blue|bold-blue)          _EP_IDX=4; _EP_BOLD=1 ;;
        bmagenta|bright-magenta|bold-magenta) _EP_IDX=5; _EP_BOLD=1 ;;
        bcyan|bright-cyan|bold-cyan)          _EP_IDX=6; _EP_BOLD=1 ;;
        bwhite|bright-white|bold-white)       _EP_IDX=7; _EP_BOLD=1 ;;
        default|none|off|"") ;;
        [0-9]|[1-9][0-9]|1[0-9][0-9]|2[0-4][0-9]|25[0-5]) _EP_IDX="$1" ;;
        *) _EP_OK=0 ;;
    esac
}

# env_prompt_wrap DIALECT NAME TEXT -> _EP_OUT
# TEXT must already be written in DIALECT's own prompt language (\u, %n, ...).
# shellcheck disable=SC2034  # _EP_OUT is read by the caller
env_prompt_wrap() {
    local dialect="$1" name="$2" text="$3" sgr
    [ "${_EP_NOCOLOR:-0}" = 1 ] && name=default
    env_prompt_index "$name"
    if [ -z "$_EP_IDX" ]; then
        _EP_OUT="$text"
        return 0
    fi
    if [ "$dialect" = zsh ]; then
        if [ "$_EP_BOLD" -eq 1 ]; then
            _EP_OUT="%B%F{$_EP_IDX}$text%f%b"
        else
            _EP_OUT="%F{$_EP_IDX}$text%f"
        fi
    else
        if [ "$_EP_IDX" -gt 7 ]; then
            sgr="0;38;5;$_EP_IDX"
        elif [ "$_EP_BOLD" -eq 1 ]; then
            sgr="1;3$_EP_IDX"
        else
            sgr="0;3$_EP_IDX"
        fi
        # In double quotes \\[ and \\e are the literal two-character sequences
        # \[ and \e, which is exactly what bash's own PS1 parser wants. The
        # \[ \] pair is what stops readline mis-counting the prompt width.
        _EP_OUT="\\[\\e[${sgr}m\\]$text\\[\\e[0m\\]"
    fi
}

# env_prompt_render DIALECT [PREFIX] -> _EP_PS1, one whole prompt string.
# Pure: reads the settings, writes only _EP_*, and never touches PS1 itself.
# That is what lets bin/env-prompt and the tests render the OTHER shell's
# dialect without being in that shell.
# shellcheck disable=SC2034  # _EP_PS1 is read by the caller
env_prompt_render() {
    local dialect="$1" prefix="${2-}" u h p out=""
    local sep="${ENV_PROMPT_SEPARATOR- : }" suffix="${ENV_PROMPT_SUFFIX-}"

    # A terminal that cannot show color, or a user who asked for none. Decided
    # here rather than in env_prompt_apply so that --show and --preview agree
    # with what a real shell would actually get.
    _EP_NOCOLOR=0
    [ -n "${NO_COLOR:-}" ] && _EP_NOCOLOR=1
    case "${TERM:-}" in ""|dumb) _EP_NOCOLOR=1 ;; esac

    if [ "$dialect" = zsh ]; then
        u='%n'
        h='@%m'
        case "${ENV_PROMPT_PATH_STYLE:-short}" in
            full) p='%~' ;;
            *)    p='%1~' ;;
        esac
        # A literal % in text the user chose would otherwise be read as a
        # prompt escape of its own.
        sep="${sep//\%/%%}"
        suffix="${suffix//\%/%%}"
        prefix="${prefix//\%/%%}"
    else
        u='\u'
        h='@\h'
        case "${ENV_PROMPT_PATH_STYLE:-short}" in
            full) p='\w' ;;
            *)    p='\W' ;;
        esac
        # Literal pattern, never ${sep//$bs/$bs2}: the variable form doubles the
        # backslash in zsh but not in bash, so the two shells would quietly
        # disagree about a separator containing one.
        sep="${sep//\\/\\\\}"
        suffix="${suffix//\\/\\\\}"
        prefix="${prefix//\\/\\\\}"
    fi

    if [ -n "$prefix" ]; then
        env_prompt_wrap "$dialect" "${ENV_PROMPT_COLOR_PREFIX:-cyan}" "($prefix)"
        out="$_EP_OUT "
    fi
    env_prompt_wrap "$dialect" "${ENV_PROMPT_COLOR_USER:-yellow}" "$u"
    out="$out$_EP_OUT"
    env_prompt_wrap "$dialect" "${ENV_PROMPT_COLOR_HOST:-green}" "$h"
    out="$out$_EP_OUT"
    env_prompt_wrap "$dialect" "${ENV_PROMPT_COLOR_SEP:-default}" "$sep"
    out="$out$_EP_OUT"
    env_prompt_wrap "$dialect" "${ENV_PROMPT_COLOR_PATH:-white}" "$p"
    out="$out$_EP_OUT"
    env_prompt_wrap "$dialect" "${ENV_PROMPT_COLOR_SEP:-default}" "$sep"
    out="$out$_EP_OUT"
    _EP_PS1="$out$suffix"
}

# env_prompt_dialect -> _EP_DIALECT. env.sh already refused every other shell.
# shellcheck disable=SC2034  # _EP_DIALECT is read by the caller
env_prompt_dialect() {
    if [ -n "${ZSH_VERSION:-}" ]; then
        _EP_DIALECT=zsh
    else
        _EP_DIALECT=bash
    fi
}

# env_prompt_apply [PREFIX] -- set PS1 for the shell this is running in. The one
# function here with a side effect, and a deliberate silent no-op everywhere it
# would be wrong: a script, a pipeline, `bash -c`, or ENV_PROMPT=off. That
# no-op is what makes this file safe for bin/env-prompt and the tests to source.
# It must never gain a "force" flag.
env_prompt_apply() {
    case "${ENV_PROMPT:-on}" in
        off|0|no) return 0 ;;
    esac
    # Both shells put i in $- when interactive.
    case "$-" in
        *i*) ;;
        *)   return 0 ;;
    esac
    env_prompt_dialect
    # %n, %m, %~ and %F all need it. It is the default, but a user's own
    # `unsetopt prompt_percent` would otherwise print every escape raw.
    [ "$_EP_DIALECT" = zsh ] && setopt prompt_percent
    env_prompt_render "$_EP_DIALECT" "${1-${ENV_PROMPT_PREFIX-}}"
    # Assigned, never exported. bash imports PS1 from the environment for an
    # interactive shell, so an exported zsh-dialect prompt shows up as a literal
    # %n@%m in a bash child -- which is what `export PROMPT` here used to do.
    PS1="$_EP_PS1"
    return 0
}

env_prompt_apply
unset _EP_IDX _EP_BOLD _EP_OK _EP_OUT _EP_PS1 _EP_DIALECT _EP_NOCOLOR
