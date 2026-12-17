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
#   gu_pkg_conf KEY        value(s) of KEY in gu.yaml, one per line
#   gu_pkg_bin_dirs        the bin_dirs list, "~/" expanded
#   gu_pkg_find NAME       path of the published NAME (gu, env-scan, ...);
#                          exit 1, printing nothing, when it is not installed
#   gu_pkg_need NAME       gu_pkg_find, or print how to install it and exit 1
#   gu_pkg_release_notes   path of the package's release-notes.bash
#   gu_pkg_install         install what is missing: the command line (Homebrew,
#                          else install.sh) and the Claude Code plugin
#
# ENVIRONMENT:
#   GU_PKG_DIR   A good-utils checkout to run instead of an installed package
#                (CI, and trying a change before it is released). When set,
#                nothing else is searched.
#
# SEARCH ORDER: GU_PKG_DIR; else PATH; else the bin_dirs of gu.yaml.
#
# FAILURE MODES AND RECOVERY:
#   - Not installed: gu_pkg_find fails. Callers stop and name the fix,
#     ./setup-env.sh --only gu. None of them falls back to skipping a check.
#   - An install that fails or is interrupted leaves what brew, claude or
#     install.sh leave; each is safe to run again, and gu_pkg_install only
#     installs what is still missing.
# =============================================================================

_GU_PKG_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

if ! declare -F yaml_subset_parse >/dev/null 2>&1; then
    # shellcheck source=yaml-subset.bash
    source "$_GU_PKG_ROOT/lib/yaml-subset.bash"
fi

gu_pkg_conf() {
    local flat
    flat="$(yaml_subset_parse "$_GU_PKG_ROOT/gu.yaml" 1)" || return 1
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

gu_pkg_release_notes() {
    local gu prefix
    gu="$(gu_pkg_need gu)" || return 1
    prefix="$("$gu" --prefix)" || { err "$gu --prefix failed"; return 1; }
    [ -f "$prefix/libexec/release-notes.bash" ] \
        || { err "$prefix/libexec/release-notes.bash is missing: upgrade gu (brew upgrade gu)"; return 1; }
    printf '%s\n' "$prefix/libexec/release-notes.bash"
}

# The command line: gu and the tools in bin/.
_gu_pkg_install_cli() {
    local formula url script found
    if found="$(gu_pkg_find env-scan)" && gu_pkg_find gu >/dev/null; then
        ok "gu command line is installed (${found%/env-scan})"
        return 0
    fi
    formula="$(gu_pkg_conf package.formula)"
    url="$(gu_pkg_conf package.installer_url)"
    if have brew; then
        confirm "Install the gu command line with Homebrew (brew install $formula)?" Y || {
            warn "Skipped gu. The pre-commit hook refuses commits until env-scan is installed."
            return 0; }
        if brew install "$formula"; then
            ok "Installed $formula"
            setup_log "GU brew install $formula"
        else
            warn "brew install $formula failed. Fix the cause above and re-run: ./setup-env.sh --only gu"
        fi
        return 0
    fi
    confirm "No Homebrew. Install the gu command line into ~/.local with its installer ($url)?" Y || {
        warn "Skipped gu. The pre-commit hook refuses commits until env-scan is installed."
        return 0; }
    script="$(mktemp "${TMPDIR:-/tmp}/gu-install.XXXXXX")" || { warn "cannot create a temp file"; return 0; }
    # Downloaded to a file first: a cut-off download must not run half a script.
    if curl -fsSL "$url" -o "$script" && bash "$script"; then
        ok "Installed gu into ~/.local"
        setup_log "GU installed with $url"
    else
        warn "The gu installer failed. Fix the cause above and re-run: ./setup-env.sh --only gu"
    fi
    rm -f "$script"
}

# The /gu:* skills, a Claude Code plugin.
_gu_pkg_install_plugin() {
    local market plugin listed
    plugin="$(gu_pkg_conf package.plugin)"
    market="$(gu_pkg_conf package.marketplace)"
    if ! have claude; then
        info "Claude Code is not installed, so the gu plugin is skipped. Later: ./setup-env.sh --only gu"
        return 0
    fi
    listed="$(claude plugin list 2>/dev/null)" || listed=""
    case "$listed" in
        *"$plugin"*) ok "Claude Code plugin $plugin is installed"; return 0 ;;
    esac
    confirm "Install the gu Claude Code plugin ($plugin, the /gu:* skills)?" Y || {
        ok "Skipped the gu plugin."
        return 0; }
    # Adding a marketplace that is already added can fail; the install decides.
    claude plugin marketplace add "$market" || true
    if claude plugin install "$plugin"; then
        ok "Installed the Claude Code plugin $plugin"
        setup_log "GU claude plugin install $plugin from $market"
    else
        warn "Could not install $plugin. Run: claude plugin marketplace add $market && claude plugin install $plugin"
    fi
}

gu_pkg_install() {
    _gu_pkg_install_cli
    _gu_pkg_install_plugin
}
