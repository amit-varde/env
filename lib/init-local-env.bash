# =============================================================================
# File: lib/init-local-env.bash
# Description: Load home Unix env files, and a project's venv and ./.env
# =============================================================================
# In an interactive shell, source the usual home files when they exist
# (~/.alias, ~/.aliases, ~/.alias.local, ~/alias.user, and the other DOTFILE_*
# families this repo already treats as personal Unix env files). .env.host is
# not loaded here: env.sh already sources that.
#
# Then, at start and after cd, load from the project, in this order:
#   1. A virtualenv you activated yourself is left alone.
#   2. Otherwise the first folder named in config/autoload.yaml (.venv, venv)
#      that holds pyvenv.cfg and bin/activate, searched from the current
#      directory up to the git root (current directory only outside a repo).
#      Leaving the project deactivates it. Only what this file activated is
#      ever deactivated.
#   3. Without one, pyenv's .python-version applies (lib/init-pyenv.bash).
#   4. ./.env, current directory only. Its variables stay set after leaving.
#
# APPROVAL: ENV_AUTOLOAD=1 loads without asking. ENV_AUTOLOAD=0 asks y/N and
# remembers either answer with a checksum of the file, so a changed file is
# asked about again. A "no" also holds under ENV_AUTOLOAD=1. env-allow [dir]
# and env-deny [dir] change an answer. With no terminal to ask on, the file is
# skipped with one line.
#
# STATE: ${XDG_CONFIG_HOME:-~/.config}/env/autoload.tsv (or
#   $ENV_AUTOLOAD_STATE), mode 600: file path, sha256, yes|no, date. Rewritten
#   whole through a temporary file and mv.
# FAILURE AND RECOVERY: an interrupted prompt records nothing and loads
#   nothing. A missing or damaged state file means "ask again"; delete it to
#   forget every answer.
#
# Interactive bash and zsh only. Scripts that source env.sh must not pick up a
# project's .env or a home alias file. zsh uses a chpwd hook; bash 3.2 has no
# chpwd, so cd, pushd and popd are wrapped. Re-sourcing env.sh (`so`) must not
# stack hooks or load the same directory twice at startup. env.sh calls
# _env_local_start last, so pyenv is already on PATH when a venv is activated.
#
# USAGE: sourced by env.sh
# =============================================================================

# _env_source_home_file PATH -- source PATH when it is a readable file you own
# and not group- or world-writable.
_env_source_home_file() {
    [ -f "$1" ] && [ -O "$1" ] && [ -r "$1" ] || return 0
    [ -n "$(find "$1" -maxdepth 0 \( -perm -0020 -o -perm -0002 \) 2>/dev/null)" ] && return 0
    # Home files are the user's own; shellcheck cannot follow them.
    # shellcheck disable=SC1090
    source "$1"
}

# _env_home_file_skipped NAME -- 0 when NAME is debris or an rc file.
_env_home_file_skipped() {
    case "$1" in
        .env.host|.profile|.bash_profile|.zprofile|.zshrc|.bashrc|.cshrc|.tcshrc|.zshenv|.zlogin|.zlogout) return 0 ;;
        *.swp|*.swo|*.swn|*.swx|*.bak|*.orig|*.rej|*.save|*.old|*.tmp|*.gpg|*.asc|*.zwc|*.pyc|*.DS_Store|*~|*.bak-*) return 0 ;;
    esac
    return 1
}

# _env_load_home_unix_files -- source typical home Unix env files, .local last.
_env_load_home_unix_files() {
    local pass f base ng=0
    [ -z "${ENV_DOTFILES_OFF:-}" ] || return 0

    if [ -n "${ZSH_VERSION:-}" ]; then
        if [[ -o null_glob ]]; then ng=1; else setopt null_glob; fi
    else
        shopt -q nullglob && ng=1
        shopt -s nullglob
    fi

    for pass in 1 2; do
        for f in \
            "$HOME/.alias" "$HOME/.aliases" "$HOME/.aliasd" "$HOME/.alias."* \
            "$HOME/.aliases."* "$HOME/.aliasd."* "$HOME/."*.alias \
            "$HOME/."*.aliases "$HOME/alias.user" "$HOME/.alias.user" \
            "$HOME/.profile."* "$HOME/.profiled" "$HOME/."*.profile \
            "$HOME/.exports" "$HOME/.exports."* "$HOME/."*.exports \
            "$HOME/.env."* "$HOME/."*.env \
            "$HOME/.functions" "$HOME/.funcs" "$HOME/.path" "$HOME/.paths" \
            "$HOME/.functions."* "$HOME/.funcs."* "$HOME/.path."* \
            "$HOME/.paths."* "$HOME/."*.functions "$HOME/."*.path
        do
            [ -e "$f" ] || continue
            base="${f##*/}"
            _env_home_file_skipped "$base" && continue
            case "$base" in
                *.local) [ "$pass" = 2 ] || continue ;;
                *)       [ "$pass" = 1 ] || continue ;;
            esac
            _env_source_home_file "$f"
        done
    done

    if [ -n "${ZSH_VERSION:-}" ]; then
        [ "$ng" = 1 ] || unsetopt null_glob
    else
        [ "$ng" = 1 ] || shopt -u nullglob
    fi
}

# _env_autoload_conf -- read config/autoload.yaml into _ENV_VENV_DIRS (one name
# per line) and _ENV_AUTOLOAD_DEFAULT.
_env_autoload_conf() {
    local flat key val
    _ENV_VENV_DIRS=""
    _ENV_AUTOLOAD_DEFAULT=0
    if ! declare -f yaml_subset_parse >/dev/null 2>&1; then
        # shellcheck source=yaml-subset.bash
        source "$BU/lib/yaml-subset.bash" || return 1
    fi
    flat="$(yaml_subset_parse "$BU/config/autoload.yaml" 1)" || {
        warn "config/autoload.yaml is not readable; no venv is activated and .env is asked about."
        return 1
    }
    while IFS=$'\t' read -r key val; do
        case "$key" in
            'venv_dirs[]') _ENV_VENV_DIRS="$_ENV_VENV_DIRS$val"$'\n' ;;
            autoload_default) _ENV_AUTOLOAD_DEFAULT="$val" ;;
        esac
    done <<EOF
$flat
EOF
}

# Where the answers live. Fixed once per shell, so that a project file that
# changes HOME or XDG_CONFIG_HOME cannot move it to an empty one.
_env_autoload_store() {
    _ENV_AUTOLOAD_STORE="${ENV_AUTOLOAD_STATE:-${XDG_CONFIG_HOME:-$HOME/.config}/env/autoload.tsv}"
}

# _env_canon FILE -- FILE with its folder's physical path, so that a symlink or
# another letter case is still the same file to the approval gate. A path with
# a control character is refused: it could forge a line of the state file.
_env_canon() {
    local dir
    case "$1" in
        *[[:cntrl:]]*) return 1 ;;
    esac
    dir="$(
        if [ -n "${ZSH_VERSION:-}" ]; then builtin cd -q "${1%/*}"; else builtin cd "${1%/*}"; fi 2>/dev/null &&
            /bin/pwd -P
    )" || return 1
    case "$dir" in *[[:cntrl:]]*) return 1 ;; esac
    printf '%s/%s\n' "$dir" "${1##*/}"
}

# _env_sha FILE -- sha256 of FILE.
_env_sha() {
    local out
    if command -v shasum >/dev/null 2>&1; then out="$(shasum -a 256 < "$1")" || return 1
    else out="$(sha256sum < "$1")" || return 1; fi
    printf '%s\n' "${out%% *}"
}

# _env_record FILE yes|no [SHA] -- remember the answer for FILE.
_env_record() {
    local store="$_ENV_AUTOLOAD_STORE" tmp sum="${3:-}"
    tmp="$store.tmp-$$"
    [ -n "$sum" ] || sum="$(_env_sha "$1")" || return 1
    if [ -e "$store" ] && [ ! -r "$store" ]; then
        warn "Cannot read $store; the answer for $1 was not saved."
        return 1
    fi
    (
        umask 077
        mkdir -p "${store%/*}" || exit 1
        {
            { [ ! -f "$store" ] || F="$1" awk -F'\t' '$1 != ENVIRON["F"]' "$store"; } &&
                printf '%s\t%s\t%s\t%s\n' "$1" "$sum" "$2" "$(date '+%Y-%m-%d %H:%M:%S')"
        } >| "$tmp" && mv -f "$tmp" "$store"
    ) || { warn "Could not write $store; the answer for $1 was not saved."; return 1; }
}

# _env_has_tty -- 0 when there is someone to ask.
_env_has_tty() { [ -t 0 ] && [ -t 2 ]; }

# _env_approved FILE -- 0 when FILE (from _env_canon) may be sourced; asks when
# it has to.
_env_approved() {
    local store="$_ENV_AUTOLOAD_STORE" rec="" auto reply sum
    auto="${ENV_AUTOLOAD:-${_ENV_AUTOLOAD_DEFAULT:-0}}"
    # Answers that cannot be read may hold a "no", so nothing loads.
    if [ -e "$store" ]; then
        [ -r "$store" ] &&
            rec="$(F="$1" awk -F'\t' '$1 == ENVIRON["F"] { print $2 " " $3 }' "$store")" ||
            { echo "not loading $1: cannot read $store" >&2; return 1; }
    fi
    if [ "$auto" = 1 ]; then
        case "$rec" in *" no") return 1 ;; esac
        return 0
    fi
    sum="$(_env_sha "$1")" || return 1
    if [ -n "$rec" ] && [ "${rec% *}" = "$sum" ]; then
        [ "${rec##* }" = yes ]
        return
    fi
    if ! _env_has_tty; then
        echo "not loading $1: not approved (run env-allow in that directory)" >&2
        return 1
    fi
    printf 'load %s? [y/N] ' "$1" >&2
    read -r reply || { echo >&2; return 1; }
    case "$reply" in
        y|Y|yes|YES) ;;
        ''|n|N|no|NO) _env_record "$1" no "$sum"; return 1 ;;
        # Typed ahead or pasted text is not an answer.
        *) echo "not loading $1: answer y or n" >&2; return 1 ;;
    esac
    if [ "$(_env_sha "$1")" != "$sum" ]; then
        echo "not loading $1: it changed while you were asked" >&2
        return 1
    fi
    _env_record "$1" yes "$sum"
    return 0
}

# _env_find_venv DIR -- set _ENV_VENV_FOUND to the venv that applies in DIR.
_env_find_venv() {
    local dir="$1" root="$1" name
    _ENV_VENV_FOUND=""
    # The walks up below end only for an absolute path.
    case "$dir" in /*) ;; *) return 0 ;; esac
    while [ -n "$root" ] && [ ! -e "$root/.git" ]; do root="${root%/*}"; done
    [ -n "$root" ] || root="$dir"
    while :; do
        while IFS= read -r name; do
            [ -n "$name" ] || continue
            if [ -f "$dir/$name/pyvenv.cfg" ] && [ -f "$dir/$name/bin/activate" ]; then
                _ENV_VENV_FOUND="$dir/$name"
                return 0
            fi
        done <<EOF
${_ENV_VENV_DIRS:-}
EOF
        [ "$dir" != "$root" ] || return 0
        dir="${dir%/*}"
        [ -n "$dir" ] || return 0
    done
}

# _env_path_drop DIR -- take DIR out of PATH.
_env_path_drop() {
    local rest=":$PATH:" item=":$1:"
    while :; do
        case "$rest" in
            *"$item"*) rest="${rest%%"$item"*}:${rest#*"$item"}" ;;
            *) break ;;
        esac
    done
    rest="${rest#:}"
    PATH="${rest%:}"
}

# _env_venv_forget -- the loader no longer has a venv active.
_env_venv_forget() {
    _ENV_VENV_ACTIVE=""
    _ENV_VENV_DIR=""
    unset ENV_AUTOLOAD_VENV
}

# _env_venv_sync -- activate the venv of the current directory, or deactivate
# the one this file activated.
_env_venv_sync() {
    local file
    _env_find_venv "$PWD"

    if [ -n "${_ENV_VENV_ACTIVE:-}" ]; then
        if [ "${VIRTUAL_ENV:-}" = "$_ENV_VENV_ACTIVE" ]; then
            [ "$_ENV_VENV_FOUND" != "${_ENV_VENV_DIR:-}" ] || return 0
            ! declare -f deactivate >/dev/null 2>&1 || deactivate
        elif [ -z "${VIRTUAL_ENV:-}" ]; then
            # You ran deactivate: stay out until you leave that project.
            _ENV_VENV_SKIP="${_ENV_VENV_DIR:-}"
        fi
        _env_venv_forget
    fi

    [ "$_ENV_VENV_FOUND" = "${_ENV_VENV_SKIP:-}" ] || _ENV_VENV_SKIP=""
    [ -n "$_ENV_VENV_FOUND" ] && [ -z "${_ENV_VENV_SKIP:-}" ] || return 0

    # A venv already active is yours, unless pyenv-virtualenv set it, or this
    # shell only inherited the variable for the same venv (PATH needs redoing).
    if [ -n "${VIRTUAL_ENV:-}" ] && [ "$VIRTUAL_ENV" != "${PYENV_VIRTUAL_ENV:-}" ]; then
        if declare -f deactivate >/dev/null 2>&1 || [ "$VIRTUAL_ENV" != "$_ENV_VENV_FOUND" ]; then
            return 0
        fi
    fi

    file="$(_env_canon "$_ENV_VENV_FOUND/bin/activate")" || return 0
    _env_approved "$file" || return 0
    echo "activating venv $_ENV_VENV_FOUND" >&2
    _ENV_VENV_DIR="$_ENV_VENV_FOUND"
    # The venv is the project's own; shellcheck cannot follow it.
    # shellcheck disable=SC1090
    source "$file" || return 0
    _ENV_VENV_ACTIVE="${VIRTUAL_ENV:-}"
    # Exported so that a shell started from this one knows the venv is ours.
    export ENV_AUTOLOAD_VENV="$_ENV_VENV_ACTIVE"
}

# _env_load_local_env -- source ./.env when it is readable and approved. The
# local names are prefixed because the sourced file sees them.
_env_load_local_env() {
    local _env_al_had="${ENV_AUTOLOAD+set}" _env_al_auto="${ENV_AUTOLOAD:-}" _env_al_file
    [ -f .env ] && [ -r .env ] || return 0
    _env_al_file="$(_env_canon "$PWD/.env")" || return 0
    _env_approved "$_env_al_file" || return 0
    echo "loading local .env at $(pwd)" >&2
    # The file is the project's own; shellcheck cannot follow it.
    # shellcheck disable=SC1090
    source "$_env_al_file"
    # A project file does not get to change the approval setting.
    if [ -n "$_env_al_had" ]; then ENV_AUTOLOAD="$_env_al_auto"; else unset ENV_AUTOLOAD; fi
}

# _env_local_sync -- everything a directory change loads; .env wins over venv.
_env_local_sync() {
    # A project file that runs cd must not load again from inside its own load.
    # Read from the call stack, so that Ctrl-C cannot leave a flag set.
    if [ -n "${ZSH_VERSION:-}" ]; then
        # shellcheck disable=SC2154  # funcstack is zsh's
        case " ${funcstack[*]:1} " in *" _env_local_sync "*) return 0 ;; esac
    else
        case " ${FUNCNAME[*]:1} " in *" _env_local_sync "*) return 0 ;; esac
    fi
    _env_venv_sync
    _env_load_local_env
    return 0
}

# _env_local_start -- the first load of a shell. env.sh calls it last.
_env_local_start() {
    [ -n "${_ENV_LOCAL_ENV_READY:-}" ] || return 0
    if [ -n "${_ENV_LOCAL_STARTED:-}" ]; then
        # Re-sourced: pyenv init has just put its shims in front of the venv.
        if [ -n "${_ENV_VENV_ACTIVE:-}" ] && [ "${VIRTUAL_ENV:-}" = "$_ENV_VENV_ACTIVE" ]; then
            _env_path_drop "$VIRTUAL_ENV/bin"
            PATH="$VIRTUAL_ENV/bin:$PATH"
        fi
        return 0
    fi
    _ENV_LOCAL_STARTED=1
    # Inherited from a parent shell that auto-activated it: start clean, so that
    # leaving the project really leaves it.
    if [ -n "${ENV_AUTOLOAD_VENV:-}" ] && [ "${VIRTUAL_ENV:-}" = "$ENV_AUTOLOAD_VENV" ] &&
        ! declare -f deactivate >/dev/null 2>&1; then
        _env_path_drop "$VIRTUAL_ENV/bin"
        unset VIRTUAL_ENV ENV_AUTOLOAD_VENV
    fi
    _env_local_sync
}

# _env_answer yes|no [DIR] -- record the answer for DIR's .env and venv.
_env_answer() {
    local dir found=0 file
    # zsh runs chpwd hooks in a subshell too; -q keeps them out of the path.
    dir="$(
        if [ -n "${ZSH_VERSION:-}" ]; then builtin cd -q "${2:-.}"; else builtin cd "${2:-.}"; fi 2>/dev/null && pwd
    )" || { err "No such directory: ${2:-.}"; return 1; }
    [ -n "${_ENV_AUTOLOAD_STORE:-}" ] || { _env_autoload_conf; _env_autoload_store; }
    _env_find_venv "$dir"
    for file in "$dir/.env" "${_ENV_VENV_FOUND:+$_ENV_VENV_FOUND/bin/activate}"; do
        [ -n "$file" ] && [ -f "$file" ] || continue
        file="$(_env_canon "$file")" || { err "Path with a control character in $dir"; return 1; }
        _env_record "$file" "$1" || return 1
        found=1
        echo "$1: $file"
    done
    [ "$found" = 1 ] || { err "No .env or venv for $dir"; return 1; }
}

env-allow() {
    _env_answer yes "${1:-.}" || return 1
    _env_local_sync
}

env-deny() {
    local denied
    _env_answer no "${1:-.}" || return 1
    [ -n "${_ENV_VENV_ACTIVE:-}" ] && [ "${VIRTUAL_ENV:-}" = "$_ENV_VENV_ACTIVE" ] || return 0
    # Deactivate only when the active venv is the one just denied.
    denied="$(_env_canon "$_ENV_VENV_FOUND/bin/activate")" || return 0
    if [ "$denied" = "$(_env_canon "$_ENV_VENV_DIR/bin/activate")" ]; then
        deactivate
        _env_venv_forget
    fi
}

# Both shells put i in $- when interactive.
case "$-" in
    *i*)
        if [ -z "${_ENV_LOCAL_ENV_READY:-}" ]; then
            _env_autoload_conf
            if [ -n "${ZSH_VERSION:-}" ]; then
                autoload -Uz add-zsh-hook
                add-zsh-hook chpwd _env_local_sync
            else
                cd() {
                    builtin cd "$@" || return
                    _env_local_sync
                }
                pushd() {
                    builtin pushd "$@" || return
                    _env_local_sync
                }
                popd() {
                    builtin popd "$@" || return
                    _env_local_sync
                }
            fi
            _ENV_LOCAL_ENV_READY=1
            _env_load_home_unix_files
            # After the home files, which may set ENV_AUTOLOAD_STATE.
            _env_autoload_store
        fi
        ;;
esac
