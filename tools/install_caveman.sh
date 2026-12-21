#!/usr/bin/env bash
# =============================================================================
# File:        tools/install_caveman.sh
# =============================================================================
#
# DESCRIPTION: Install caveman (https://github.com/JuliusBrussee/caveman,
#   Apache-2.0): the `caveman` command, which makes coding agents answer shorter
#   and read less, and wires itself into every agent it finds (Claude Code,
#   Codex, Gemini CLI and more). Safe to re-run.
#
#   Upstream's one installer is `npx @caveman-ai/cli@latest` (Node 22.13 or
#   newer). It is interactive: it lists the agents it found and the files it
#   will change, and waits for Enter. This script therefore needs a terminal
#   for install, update and reinstall, and refuses, with the command to run by
#   hand, when there is none (exit 3: skipped, not failed). --dry-run needs
#   neither a terminal nor Node.
#
#   WHAT IT CHANGES. Caveman edits the settings of each agent it finds, for
#   Claude Code the hooks and status line in ~/.claude/settings.json, and can
#   send requests through its own local proxy. Read what it shows before you
#   press Enter. Its optional "Auto" routing talks to Caveman Cloud only after
#   you sign in (`caveman login`); `caveman off routing` stops it.
#
#   MODES. install leaves an installed caveman alone. update and reinstall both
#   run the same @latest command again: upstream says that an older copy on the
#   machine wins unless @latest is named, and re-running it is its update path.
#
# USAGE:
#   tools/install_caveman.sh [--update | --reinstall] [--dry-run]
#   tools/install.sh --tool caveman
#   env-install caveman
#
# SETTINGS: config/ai-tools.yaml (caveman.package, .command, .min_node)
# ENVIRONMENT: NVM_DIR (default ~/.nvm): nvm is loaded when node is not on PATH.
#   INSTALL_TTY_DEVICE (default /dev/tty): the terminal the installer reads. Only
#   tests/test-install-caveman.sh sets it.
#
# EXIT CODES:
#   0 - Done, or already installed
#   1 - Node is missing or older than min_node, or npx failed
#   3 - No terminal for the interactive installer: skipped, command printed
#
# STATE: whatever caveman writes under each agent's config dir and
#   ~/.config/caveman/. Nothing is written into this repo.
# FAILURE AND RECOVERY: a run that fails or is killed part way is run again;
#   upstream's installer is safe to re-run. `caveman doctor` lists one problem
#   per line with its fix. Remove with upstream's uninstall (see its README).
# =============================================================================
set -u
. "$(dirname "$0")/lib.sh"
parse_mode "$@"

pkg="$(ai_tool_conf caveman.package)" || exit 1
cmd="$(ai_tool_conf caveman.command)" || exit 1
min_node="$(ai_tool_conf caveman.min_node)" || exit 1
tty_dev="${INSTALL_TTY_DEVICE:-/dev/tty}"   # tests point this at a file or at nothing

if [ "$MODE" = install ] && command -v "$cmd" >/dev/null 2>&1; then
  echo "already installed: $cmd ($(command -v "$cmd"))"
  exit 0
fi

# node_ok MIN: the node on PATH is MIN or newer (major.minor.patch).
node_ok() {
  local have
  have="$(node --version 2>/dev/null)" || return 1
  have="${have#v}"
  [ "$(printf '%s\n%s\n' "$1" "$have" | sort -t. -k1,1n -k2,2n -k3,3n | head -n 1)" = "$1" ]
}

if [ "$DRY" -eq 1 ]; then
  echo "[dry-run] npx $pkg   (needs Node $min_node or newer and a terminal)"
  exit 0
fi

if ! command -v node >/dev/null 2>&1 && [ -s "${NVM_DIR:-$HOME/.nvm}/nvm.sh" ]; then
  # shellcheck disable=SC1091
  . "${NVM_DIR:-$HOME/.nvm}/nvm.sh" >/dev/null 2>&1 || true
fi
if ! command -v node >/dev/null 2>&1 || ! command -v npx >/dev/null 2>&1; then
  echo "caveman needs Node.js $min_node or newer (node and npx). Run: env-install nvm   then: nvm install 22" >&2
  exit 1
fi
node_ok "$min_node" || {
  echo "caveman needs Node.js $min_node or newer; this is $(node --version). Run: nvm install 22" >&2
  exit 1
}

if ! { : <"$tty_dev"; } 2>/dev/null; then
  echo "caveman's installer is interactive and there is no terminal. Run it by hand:"
  echo "    npx $pkg"
  exit 3
fi

echo "running upstream's installer ($MODE): npx $pkg"
npx "$pkg" <"$tty_dev" || { echo "npx $pkg failed; run it again" >&2; exit 1; }
