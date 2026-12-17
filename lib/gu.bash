# shellcheck shell=bash
# =============================================================================
# File:        lib/gu.bash
# =============================================================================
#
# DESCRIPTION: Find the installed gu package (amit-varde/good-utils) and read
#   its settings from config/tools.yaml. env does not carry gu, env-scan or the
#   other tools itself; this is the one place that knows where they are.
#   Sourced after lib/common.bash.
#
#   Not named init-*, so env.sh's module loop does not source it into shells.
#
# FUNCTIONS:
#   gu_conf KEY     print gu.KEY from config/tools.yaml; return 1 when the file
#                   cannot be read or has no such key
#   gu_tool NAME    print the path of an installed tool (gu, env-scan ...);
#                   return 1 when the package is not installed
#   gu_path FILE    print the path of a file the package ships (tools/...)
#   gu_lib NAME     print the path of a library the package ships
#   gu_present      exit 0 when the package is installed
#
# WHERE IT LOOKS, first match wins:
#   $GU_BIN_DIR (when set, only there: CI points it at a checkout's bin/),
#   Homebrew's bin, ~/.local/bin (the installer), then PATH.
#   A candidate counts only when the gu command sits beside it in the package
#   (../plugins/gu/bin/gu), so a leftover env-scan from an old env checkout on
#   PATH is never taken for the package.
#
# STATE: none. Nothing is written.
# =============================================================================

if ! declare -F die >/dev/null 2>&1; then
    printf 'ERROR: lib/gu.bash must be sourced after lib/common.bash\n' >&2
    return 1 2>/dev/null || exit 1
fi

_GU_ENV_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
if ! declare -F yaml_subset_parse >/dev/null 2>&1; then
    # shellcheck source=yaml-subset.bash
    source "$_GU_ENV_DIR/lib/yaml-subset.bash"
fi

gu_conf() { # key
    local flat
    flat="$(yaml_subset_parse "$_GU_ENV_DIR/config/tools.yaml" 0)" || return 1
    printf '%s\n' "$flat" | awk -F'\t' -v k="gu.$1" '$1 == k { print $2; found = 1 } END { exit !found }'
}

# _gu_root FILE -> the package root of an installed tool, or nothing. The bin/
# links of Homebrew and the installer resolve into <root>/bin or
# <root>/plugins/gu/bin.
_gu_root() {
    local real dir
    real="$(realpath "$1" 2>/dev/null)" || return 1
    dir="$(dirname "$real")"
    case "$dir" in
        */plugins/gu/bin) dir="${dir%/plugins/gu/bin}" ;;
        */bin)            dir="${dir%/bin}" ;;
        *)                return 1 ;;
    esac
    [ -x "$dir/plugins/gu/bin/gu" ] && [ -x "$dir/bin/env-scan" ] || return 1
    printf '%s\n' "$dir"
}

# The directories to look in, one per line.
_gu_bin_dirs() {
    if [ -n "${GU_BIN_DIR:-}" ]; then printf '%s\n' "$GU_BIN_DIR"; return; fi
    local brew_prefix=""
    command -v brew >/dev/null 2>&1 && brew_prefix="$(brew --prefix 2>/dev/null)"
    [ -z "$brew_prefix" ] || printf '%s\n' "$brew_prefix/bin"
    printf '%s\n' /opt/homebrew/bin /usr/local/bin /home/linuxbrew/.linuxbrew/bin "$HOME/.local/bin"  # env-scan:ignore - Homebrew's own install path, not a user's home
    local found
    found="$(command -v env-scan 2>/dev/null)" && dirname "$found"
}

gu_tool() { # name
    local dir root path
    while IFS= read -r dir; do
        [ -n "$dir" ] && [ -x "$dir/env-scan" ] || continue
        root="$(_gu_root "$dir/env-scan")" || continue
        if [ "$1" = gu ]; then path="$root/plugins/gu/bin/gu"; else path="$root/bin/$1"; fi
        [ -x "$path" ] || continue
        printf '%s\n' "$path"
        return 0
    done <<EOF
$(_gu_bin_dirs)
EOF
    return 1
}

gu_present() { gu_tool gu >/dev/null; }

gu_path() { # path relative to the package root
    local scan root
    scan="$(gu_tool env-scan)" || return 1
    root="$(_gu_root "$scan")" || return 1
    [ -f "$root/$1" ] || return 1
    printf '%s\n' "$root/$1"
}

gu_lib() { gu_path "lib/$1"; } # name
