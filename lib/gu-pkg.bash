#!/usr/bin/env bash
# =============================================================================
# File:        lib/gu-pkg.bash
# =============================================================================
#
# DESCRIPTION: The published gu package (good-utils): find it and install it.
#   env holds no copy of gu, env-scan or env-scan-commits. Everything here that
#   needs one asks this module, so there is one answer to "which copy runs".
#
# USAGE:
#   source "$BU/lib/common.bash"     # first: log helpers, confirm, die
#   source "$BU/lib/gu-pkg.bash"
#
# FUNCTIONS:
#   gu_pkg_conf KEY        value(s) of KEY in config/gu.yaml, one per line
#   gu_pkg_bin_dirs        the bin_dirs list, "~/" expanded
#   gu_pkg_find NAME       path of the published NAME (gu, env-scan, ...);
#                          exit 1, printing nothing, when it is not installed
#   gu_pkg_need NAME       gu_pkg_find, or print how to install it and exit 1
#   gu_pkg_path REL        path of a file inside the installed package
#                          (lib/scan-patterns.bash, tools/gh_ruleset.sh)
#   gu_pkg_present         exit 0 when both halves are there: the command line
#                          and, where there is a claude, the plugin
#   gu_pkg_install         setup-env.sh's gu step: ask, then run
#                          tools/install_gu.sh, the one installer
#
# ENVIRONMENT:
#   GU_PKG_DIR   A good-utils checkout to run instead of an installed package
#                (CI, and trying a change before it is released). When set,
#                nothing else is searched.
#
# SEARCH ORDER: GU_PKG_DIR; else PATH; else the bin_dirs of config/gu.yaml.
#
# FAILURE MODES AND RECOVERY:
#   - Not installed: gu_pkg_find fails. Callers stop and name the fix,
#     ./setup-env.sh --only gu. None of them falls back to skipping a check.
#   - An install that fails or is interrupted leaves what brew, claude or
#     install.sh leave; each is safe to run again, and tools/install_gu.sh only
#     installs what is still missing.
# =============================================================================

_GU_PKG_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

if ! declare -F yaml_subset_parse >/dev/null 2>&1; then
    # shellcheck source=yaml-subset.bash
    source "$_GU_PKG_ROOT/lib/yaml-subset.bash"
fi

gu_pkg_conf() {
    local flat
    flat="$(yaml_subset_parse "$_GU_PKG_ROOT/config/gu.yaml" 1)" || return 1
    printf '%s\n' "$flat" | awk -F'\t' -v k="$1" '$1 == k || $1 == k "[]" { print $2 }'
}

gu_pkg_bin_dirs() {
    local dir
    while IFS= read -r dir; do
        # shellcheck disable=SC2088  # the two characters "~/" in the file, expanded here
        case "$dir" in "~/"*) dir="$HOME/${dir#??}" ;; esac
        [ -z "$dir" ] || printf '%s\n' "$dir"
    done < <(gu_pkg_conf bin_dirs)
}

gu_pkg_find() {
    local name="$1" found dir
    if [ -n "${GU_PKG_DIR:-}" ]; then
        # A checkout keeps gu inside the plugin and the other tools in bin/.
        if [ "$name" = gu ]; then found="$GU_PKG_DIR/plugins/gu/bin/gu"; else found="$GU_PKG_DIR/bin/$name"; fi
        [ -x "$found" ] || return 1
        printf '%s\n' "$found"
        return 0
    fi
    # Only a real file: command -v also answers with an alias or a function.
    found="$(command -v "$name" 2>/dev/null)" || found=""
    case "$found" in
        /*) printf '%s\n' "$found"; return 0 ;;
    esac
    while IFS= read -r dir; do
        [ -x "$dir/$name" ] || continue
        printf '%s\n' "$dir/$name"
        return 0
    done < <(gu_pkg_bin_dirs)
    return 1
}

gu_pkg_need() {
    gu_pkg_find "$1" && return 0
    err "$1 is not installed (it comes from the gu package). Install: $_GU_PKG_ROOT/setup-env.sh --only gu"
    return 1
}

gu_pkg_path() {
    local gu prefix
    gu="$(gu_pkg_need gu)" || return 1
    prefix="$("$gu" --prefix)" || { err "$gu --prefix failed"; return 1; }
    # gu --prefix is <package>/plugins/gu.
    [ -f "$prefix/../../$1" ] \
        || { err "the gu package has no $1: upgrade it (env-update gu)"; return 1; }
    printf '%s\n' "$(cd "$prefix/../.." && pwd)/$1"
}

gu_pkg_present() {
    gu_pkg_find gu >/dev/null && gu_pkg_find env-scan >/dev/null || return 1
    command -v claude >/dev/null 2>&1 || return 0
    claude plugin list 2>/dev/null | grep -qF "$(gu_pkg_conf package.plugin)"
}

gu_pkg_install() {
    if gu_pkg_present; then
        ok "gu and its Claude Code plugin are installed"
        return 0
    fi
    confirm "Install what is missing of gu ($(gu_pkg_conf package.formula) and the Claude Code plugin $(gu_pkg_conf package.plugin))?" Y || {
        warn "Skipped gu. The pre-commit hook refuses commits until env-scan is installed."
        return 0; }
    if bash "$_GU_PKG_ROOT/tools/install_gu.sh"; then
        setup_log "GU installed with tools/install_gu.sh"
    else
        warn "gu did not install completely. Fix the cause above and re-run: ./setup-env.sh --only gu"
    fi
}
