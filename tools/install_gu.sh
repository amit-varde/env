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
#   Renamed marketplace (package.old_marketplace): Claude Code cannot rename a
#   marketplace it has added, and adding the repository again keeps the old
#   name. So when the old name is still added from package.marketplace, in
#   every mode, before the plugin is installed:
#     1 copy package.user_settings from the old plugin data folder to the new
#       one, never over a file that is there
#     2 claude plugin uninstall <plugin>@<old name>
#     3 claude plugin marketplace remove <old name>
#   A marketplace of the old name from any other source is left alone. One
#   added from a checkout of the repository is not replaced either: the run
#   names that checkout's setup.sh and exits 1.
#
# USAGE:
#   tools/install_gu.sh [--update | --reinstall] [--dry-run]
#   tools/install.sh --tool gu
#
# SETTINGS: config/gu.yaml (formula, installer URL, marketplace, plugin,
#   old_marketplace, user_settings)
# ENVIRONMENT: CLAUDE_CONFIG_DIR, else ~/.claude, holds the plugin data folders.
# NEEDS: python3, only when a marketplace of the old name is added.
#
# EXIT CODES:
#   0 - Done, or already installed
#   1 - A step failed; the message says which
#
# STATE: Homebrew's cellar or ~/.local/share/gu, and Claude Code's plugin list
#   under ~/.claude. The one file written there directly is the copy of
#   user_settings; the rest goes through `claude plugin`, which also edits the
#   user's settings.json. Nothing is written into this repo.
# FAILURE AND RECOVERY: the two halves are independent. A run that fails or is
#   killed part way is run again: it installs only what is still missing.
#   A move that stops between its steps leaves no plugin, or the old one; the
#   next run finishes it, and user_settings is then in the new folder. When the
#   repository still publishes the old name, the old plugin is put back with
#   that file and the run exits 1.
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

# repo_slug REPO-OR-URL: owner/repo in lower case, so that the ways of naming
# one GitHub repository compare equal.
repo_slug() {
  printf '%s\n' "$1" \
    | sed -E 's#^(https?://|ssh://git@|git://)github\.com/##; s#^git@github\.com:##; s#/$##; s#\.git$##' \
    | tr '[:upper:]' '[:lower:]'
}

# marketplace_source NAME: "<kind><TAB><repo, url or path>" of an added one.
marketplace_source() {
  claude plugin marketplace list --json 2>/dev/null | python3 -I -c '
import json, sys
for m in json.load(sys.stdin):
    if m.get("name") == sys.argv[1]:
        print(m.get("source", ""), m.get("repo") or m.get("url") or m.get("path") or "", sep="\t")
' "$1"
}

# carry_settings PLUGIN FROM TO: the user's own file lives in a folder named
# after the marketplace, and uninstalling a plugin deletes that folder, so this
# runs first. Copied through a temporary name, so that a killed run leaves no
# half file that the next one would keep. Sets COPIED to the file it made.
COPIED=""
carry_settings() {
  local file data from to
  file="$(gu_pkg_conf package.user_settings)"
  [ -n "$file" ] || return 0
  data="${CLAUDE_CONFIG_DIR:-$HOME/.claude}/plugins/data"
  from="$data/$1-$2/$file"
  to="$data/$1-$3/$file"
  [ -f "$from" ] && [ ! -e "$to" ] || return 0
  echo "copying your settings: $from -> $to"
  run mkdir -p "$data/$1-$3" && run cp -p "$from" "$to.tmp" && run mv "$to.tmp" "$to" || return 1
  COPIED="$to"
}

# put_back PLUGIN OLD NEW: the old plugin again, with the user's file. The copy
# made for the new name goes, so that a later move takes the file as it is then.
put_back() {
  local made="$COPIED"
  run claude plugin install "$1@$2" || return 1
  carry_settings "$1" "$3" "$2" || return 1
  [ -z "$made" ] || run rm -f "$made"
}

# drop_old_marketplace REPO ID: remove the old name of ID's marketplace when it
# is still added from REPO, so that plugin() adds REPO under the new name. Sets
# MOVED=1 when it removed it. See the header.
MOVED=0
drop_old_marketplace() {
  local market="$1" id="$2" old line kind from origin
  old="$(gu_pkg_conf package.old_marketplace)"
  [ -n "$old" ] && [ "$old" != "${id#*@}" ] || return 0
  claude_has_marketplace "$old" || return 0
  if ! line="$(marketplace_source "$old")" || [ -z "$line" ]; then
    err "cannot tell where the Claude Code marketplace $old comes from (python3 and 'claude plugin marketplace list --json' are needed): the plugin was left as it is"
    return 1
  fi
  IFS=$'\t' read -r kind from <<< "$line"
  case "$kind" in
    github|git)
      [ "$(repo_slug "$from")" != "$(repo_slug "$market")" ] || kind=ours ;;
    directory)
      origin="$(git -C "$from" remote get-url origin 2>/dev/null)" || origin=""
      if [ "$(repo_slug "$origin")" = "$(repo_slug "$market")" ]; then
        err "the Claude Code marketplace $old is your checkout $from: not replaced. Move it with $from/setup.sh, then: env-install gu"
        return 1
      fi ;;
  esac
  if [ "$kind" != ours ]; then
    echo "left alone: the Claude Code marketplace $old comes from $from, not from $market"
    return 0
  fi
  echo "the Claude Code marketplace $old was renamed to ${id#*@}: removing $old"
  carry_settings "${id%@*}" "$old" "${id#*@}" || return 1
  if claude_has_plugin "${id%@*}@$old"; then
    run claude plugin uninstall "${id%@*}@$old" || return 1
  fi
  run claude plugin marketplace remove "$old" || return 1
  MOVED=1
}

# A settings file can declare the old id without the marketplace ever having
# been added, which no `claude plugin` command removes. Name it; do not edit it.
report_old_entries() { # ID
  local old f
  old="$(gu_pkg_conf package.old_marketplace)"
  [ -n "$old" ] && ! claude_has_marketplace "$old" || return 0
  for f in "${CLAUDE_CONFIG_DIR:-$HOME/.claude}"/settings.json "${CLAUDE_CONFIG_DIR:-$HOME/.claude}"/settings.local.json; do
    if grep -qF "\"${1%@*}@$old\"" "$f" 2>/dev/null; then
      echo "note: $f still names ${1%@*}@$old: remove that entry, and $old under extraKnownMarketplaces"
    fi
  done
}

plugin() {
  local name market id old
  if ! command -v claude >/dev/null 2>&1; then
    echo "claude is not installed: skipped the Claude Code plugin. Install it (env-install claude), then: env-install gu"
    return 0
  fi
  market="$(setting marketplace)" || return 1
  id="$(setting plugin)" || return 1
  name="${id#*@}"                      # plugin ids are <plugin>@<marketplace name>
  drop_old_marketplace "$market" "$id" || return 1
  report_old_entries "$id"
  if ! claude_has_marketplace "$name"; then
    echo "adding the Claude Code marketplace $market"
    # Adding one that is already there can fail; the install below decides.
    run claude plugin marketplace add "$market" || true
    # Just removed and back under the old name: the repository is not renamed
    # yet. Put the old plugin back rather than leave the machine without one.
    old="$(gu_pkg_conf package.old_marketplace)"
    if [ "$MOVED" -eq 1 ] && [ "$DRY" -eq 0 ] && ! claude_has_marketplace "$name" && claude_has_marketplace "$old"; then
      err "$market still publishes the marketplace as $old, not $name: putting ${id%@*}@$old back"
      put_back "${id%@*}" "$old" "$name"
      return 1
    fi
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
