# =============================================================================
# File: lib/init-local-env.bash
# Description: Load home Unix env files, and ./.env after cd
# =============================================================================
# In an interactive shell, source the usual home files when they exist
# (~/.alias, ~/.aliases, ~/.alias.local, ~/alias.user, and the other DOTFILE_*
# families this repo already treats as personal Unix env files). Then, at
# start and after cd, if the current directory has a readable .env, print
# "loading local .env at <pwd>" and source it. Variables stay set after
# leaving. .env.host is not loaded here: env.sh already sources that.
#
# Interactive bash and zsh only. Scripts that source env.sh must not pick up a
# project's .env or a home alias file. zsh uses a chpwd hook; bash 3.2 has no
# chpwd, so cd, pushd and popd are wrapped. Re-sourcing env.sh (`so`) must not
# stack hooks or load the same directory twice at startup.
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

# _env_load_local_env -- source ./.env when it is a readable file.
_env_load_local_env() {
    [ -f .env ] && [ -r .env ] || return 0
    echo "loading local .env at $(pwd)"
    # The file is the project's own; shellcheck cannot follow it.
    # shellcheck disable=SC1091
    source ./.env
}

# Both shells put i in $- when interactive.
case "$-" in
    *i*)
        if [ -z "${_ENV_LOCAL_ENV_READY:-}" ]; then
            if [ -n "${ZSH_VERSION:-}" ]; then
                autoload -Uz add-zsh-hook
                add-zsh-hook chpwd _env_load_local_env
            else
                cd() {
                    builtin cd "$@" || return
                    _env_load_local_env
                }
                pushd() {
                    builtin pushd "$@" || return
                    _env_load_local_env
                }
                popd() {
                    builtin popd "$@" || return
                    _env_load_local_env
                }
            fi
            _ENV_LOCAL_ENV_READY=1
            _env_load_home_unix_files
            _env_load_local_env
        fi
        ;;
esac
