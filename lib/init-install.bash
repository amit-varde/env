# =============================================================================
# File: lib/init-install.bash
# Description: Shell front doors for tools/install.sh and tools/install_pydev.sh
# =============================================================================
# env-install [all|missing|installed|update|reinstall|<tool>...] [options]
# A bare word is a shorthand: a tool name becomes --tool <name>, and the five
# words above become the matching selector and mode. Options are passed through,
# as is the value after --tool or --mode, so shorthands and options mix:
# "env-install gu --mode update" and "env-install --all --mode reinstall".
#
# USAGE: sourced by env.sh
# =============================================================================

env-install() {
    local install="$BU/tools/install.sh" a value=0
    [ -x "$install" ] || { echo "Not found: $install" >&2; return 2; }
    if [ $# -eq 0 ]; then "$install"; return; fi
    local args=()
    for a in "$@"; do
        # The word after --tool or --mode belongs to that option.
        if [ "$value" -eq 1 ]; then args+=("$a"); value=0; continue; fi
        case "$a" in
            --tool|--mode) args+=("$a"); value=1 ;;
            all)       args+=(--all) ;;
            missing)   args+=(--missing) ;;
            installed) args+=(--installed) ;;
            update)    args+=(--installed --mode update) ;;
            reinstall) args+=(--all --mode reinstall) ;;
            -*) args+=("$a") ;;
            *) args+=(--tool "$a") ;;
        esac
    done
    "$install" "${args[@]}"
}

pydev-install() { "$BU/tools/install_pydev.sh" "$@"; }
