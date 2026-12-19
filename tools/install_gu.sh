#!/usr/bin/env bash
# =============================================================================
# File:        tools/install_gu.sh
# =============================================================================
#
# DESCRIPTION: Install gu (amit-varde/good-utils): the command and shell tools,
#   and its Claude Code plugin. Safe to re-run; each half is skipped when it is
#   already there.
#
#   Command line: the Homebrew formula when brew is available, else the
#   package's own installer, which puts it under ~/.local.
#   Claude Code:  adds the marketplace and installs the plugin, so the skills
#   run as /gu-<category>-<function>. Skipped, with a message, when claude is not installed.
#
# USAGE:
#   tools/install_gu.sh [--update | --reinstall] [--dry-run]
#   tools/install.sh --tool gu
#
# SETTINGS: config/gu.yaml (formula, installer URL, marketplace, plugin)
#
# EXIT CODES:
#   0 - Done, or already installed
#   1 - A step failed; the message says which
#
# STATE: Homebrew's cellar or ~/.local/share/gu, and Claude Code's plugin list
#   under ~/.claude. Nothing is written into this repo.
# FAILURE AND RECOVERY: the two halves are independent. A run that fails or is
#   killed part way is run again: it installs only what is still missing.
# =============================================================================
set -u
. "$(dirname "$0")/lib.sh"
# shellcheck source=../lib/gu-pkg.bash
. "$(dirname "$0")/../lib/gu-pkg.bash"
parse_mode "$@"

setting() { # key under package: in config/gu.yaml
  local v
  v="$(gu_pkg_conf "package.$1")" && [ -n "$v" ] || die "config/gu.yaml has no package.$1"
  printf '%s\n' "$v"
}

have_brew() {
  command -v brew >/dev/null 2>&1 || [ -x /opt/homebrew/bin/brew ] || [ -x /usr/local/bin/brew ]
}

# A copy from the installer keeps being managed by the installer, even on a
# machine that has brew: two copies of gu would shadow each other.
from_installer() { [ -f "$HOME/.local/share/gu/installed.txt" ]; }

cli_brew() {
  local formula
  formula="$(setting formula)" || return 1
  ensure_brew || return 1
  if ! brew_has formula "$formula"; then
    echo "installing $formula"
    run brew install "$formula"
    return
  fi
  case "$MODE" in
    update)    echo "updating $formula"
               run brew upgrade "$formula" || { brew_has formula "$formula" && echo "already current: $formula"; } ;;
    reinstall) echo "reinstalling $formula"; run brew reinstall "$formula" ;;
    *)         echo "already installed: $formula" ;;
  esac
}

cli_installer() {
  local url tmp rc=0
  url="$(setting installer_url)" || return 1
  if [ "$MODE" = install ] && gu_pkg_find env-scan >/dev/null && gu_pkg_find gu >/dev/null; then
    echo "already installed: gu ($(gu_pkg_find gu))"
    return 0
  fi
  if [ "$DRY" -eq 1 ]; then
    echo "[dry-run] download $url and run it (mode: $MODE)"
    return 0
  fi
  have curl || { err "curl is needed to download $url"; return 1; }
  tmp="$(mktemp "${TMPDIR:-/tmp}/gu-install.XXXXXX")" || return 1
  # Downloaded to a file first, never piped: a cut-off download runs nothing.
  if ! curl -fsSL --proto '=https' --proto-redir '=https' -o "$tmp" "$url"; then
    err "cannot download $url"; rm -f "$tmp"; return 1
  fi
  if [ "$MODE" = reinstall ] && from_installer; then
    bash "$tmp" --uninstall || rc=1
  fi
  [ "$rc" -eq 0 ] && { bash "$tmp" || rc=1; }
  rm -f "$tmp"
  return "$rc"
}

# claude_has_plugin ID / claude_has_marketplace NAME: exit 0 when listed.
claude_has_plugin() { claude plugin list 2>/dev/null | grep -qF "$1"; }
claude_has_marketplace() {
  claude plugin marketplace list 2>/dev/null | grep -qE "(^|[[:space:]])$1[[:space:]]*$"
}

plugin() {
  local name market id
  if ! command -v claude >/dev/null 2>&1; then
    echo "claude is not installed: skipped the Claude Code plugin. Install it (env-install claude), then: env-install gu"
    return 0
  fi
  market="$(setting marketplace)" || return 1
  id="$(setting plugin)" || return 1
  name="${id#*@}"                      # plugin ids are <plugin>@<marketplace name>
  if ! claude_has_marketplace "$name"; then
    echo "adding the Claude Code marketplace $market"
    # Adding one that is already there can fail; the install below decides.
    run claude plugin marketplace add "$market" || true
  fi
  if ! claude_has_plugin "$id"; then
    echo "installing the Claude Code plugin $id"
    run claude plugin install "$id"
    return
  fi
  case "$MODE" in
    update)    echo "updating the Claude Code plugin $id"
               run claude plugin marketplace update "$name" && run claude plugin update "$id" ;;
    reinstall) echo "reinstalling the Claude Code plugin $id"
               run claude plugin uninstall "$id" && run claude plugin install "$id" ;;
    *)         echo "already installed: Claude Code plugin $id" ;;
  esac
}

fail=0
if have_brew && ! from_installer; then cli_brew || fail=1
else cli_installer || fail=1; fi
plugin || fail=1
exit "$fail"
