#!/usr/bin/env bash
# =============================================================================
# File:        tools/install_graphify.sh
# =============================================================================
#
# DESCRIPTION: Install graphify (https://github.com/Graphify-Labs/graphify,
#   Apache-2.0): the `graphify` command, which turns a codebase into a queryable
#   knowledge graph, and its /graphify skill for Claude Code. Safe to re-run.
#
#   Command:     `uv tool install graphifyy`, else `pipx install graphifyy`
#                (the PyPI name has two y's). uv is preferred: it keeps the tool
#                in its own environment and fetches a Python that fits. pipx
#                uses the Python on PATH, which must be 3.11.5 or newer.
#   Claude Code: `graphify install`, which writes the skill into the Claude
#                config dir. Skipped, with a message, when claude is not
#                installed: install claude, then `env-install graphify
#                --mode update`.
#
#   MODES. install leaves an installed graphify alone. update upgrades the
#   package (uv tool upgrade, pipx upgrade) and runs `graphify install` again to
#   refresh the skill. reinstall removes the tool environment and builds it
#   again (uv tool install --reinstall, pipx reinstall), then the same skill
#   step. Neither needs --allow-destructive: nothing of yours lives in
#   the tool environment. graphify-out/ folders in your projects are not touched.
#
# USAGE:
#   tools/install_graphify.sh [--update | --reinstall] [--dry-run]
#   tools/install.sh --tool graphify
#   env-install graphify
#
# SETTINGS: config/ai-tools.yaml (graphify.package, .command, .skill_marker,
#   .min_python)
# ENVIRONMENT: CLAUDE_CONFIG_DIR, else ~/.claude, holds the skill.
#
# EXIT CODES:
#   0 - Done, already installed, or the skill step skipped (no claude)
#   1 - Neither uv nor pipx, a Python that is too old, or a step failed
#
# STATE: uv's or pipx's tool environment (uv tool dir, ~/.local/pipx) and the
#   skill under the Claude config dir. Nothing is written into this repo.
# FAILURE AND RECOVERY: the two halves are independent. A run that fails or is
#   killed after the package is there and before the skill is written is run
#   again: it sees the command on PATH but no skill file, and runs only
#   `graphify install`. Remove with `graphify uninstall`, then `uv tool
#   uninstall graphifyy` (or `pipx uninstall graphifyy`).
# =============================================================================
set -u
. "$(dirname "$0")/lib.sh"
parse_mode "$@"

pkg="$(ai_tool_conf graphify.package)" || exit 1
cmd="$(ai_tool_conf graphify.command)" || exit 1
marker="$(ai_tool_conf graphify.skill_marker)" || exit 1
min_py="$(ai_tool_conf graphify.min_python)" || exit 1
skill_file="${CLAUDE_CONFIG_DIR:-$HOME/.claude}/$marker"

# python_ok MIN: the python3 on PATH is MIN or newer (MIN is major.minor.patch).
python_ok() {
  python3 - "$1" <<'PY' 2>/dev/null
import sys
need = tuple(int(x) for x in sys.argv[1].split("."))
sys.exit(0 if sys.version_info[:3] >= need else 1)
PY
}

# Which installer. A dry run with neither assumes uv, so the plan can be read.
tool=""
if command -v uv >/dev/null 2>&1; then tool=uv
elif command -v pipx >/dev/null 2>&1; then tool=pipx
elif [ "$DRY" -eq 1 ]; then tool=uv; echo "[dry-run] neither uv nor pipx is on PATH; commands below assume uv"
fi

# The tool's bin folder is not always on PATH in this shell yet.
add_tool_bin_to_path() {
  local d
  if [ "$tool" = uv ] && command -v uv >/dev/null 2>&1; then d="$(uv tool dir --bin 2>/dev/null)"
  elif [ "$tool" = pipx ]; then d="$(pipx environment --value PIPX_BIN_DIR 2>/dev/null)"
  else d=""; fi
  [ -n "$d" ] && case ":$PATH:" in *":$d:"*) ;; *) PATH="$d:$PATH"; export PATH ;; esac
}

package_step() {
  if [ -z "$tool" ]; then
    echo "graphify needs uv or pipx and neither is on PATH." >&2
    echo "  uv:   brew install uv   (or: curl -LsSf https://astral.sh/uv/install.sh | sh)" >&2
    echo "  pipx: brew install pipx (or: python3 -m pip install --user pipx)" >&2
    echo "Then run: env-install graphify" >&2
    exit 1
  fi
  if [ "$tool" = pipx ] && [ "$DRY" -eq 0 ] && ! python_ok "$min_py"; then
    echo "graphify needs Python $min_py or newer for pipx; python3 on PATH is $(python3 --version 2>&1)." >&2
    echo "  Install uv instead (it fetches a Python that fits), or put a newer python3 on PATH." >&2
    exit 1
  fi
  echo "installing $pkg with $tool ($MODE)"
  case "$tool:$MODE" in
    uv:update)        run uv tool upgrade "$pkg" ;;
    uv:reinstall)     run uv tool install --reinstall "$pkg" ;;
    uv:*)             run uv tool install "$pkg" ;;
    pipx:update)      run pipx upgrade "$pkg" ;;
    pipx:reinstall)   run pipx reinstall "$pkg" ;;
    pipx:*)           run pipx install "$pkg" ;;
  esac || { echo "$tool could not install $pkg; run it again after fixing the error above" >&2; exit 1; }
  [ "$DRY" -eq 1 ] || add_tool_bin_to_path
  if [ "$DRY" -eq 0 ] && ! command -v "$cmd" >/dev/null 2>&1; then
    echo "$pkg is installed but '$cmd' is not on PATH." >&2
    [ "$tool" = uv ] && echo "  Run: uv tool update-shell   then open a new shell" >&2
    [ "$tool" = pipx ] && echo "  Run: pipx ensurepath        then open a new shell" >&2
    exit 1
  fi
}

skill_step() {
  if ! command -v claude >/dev/null 2>&1; then
    echo "claude is not installed: skipping the /graphify skill. Install claude, then: env-install graphify --mode update"
    return 0
  fi
  echo "registering the /graphify skill with Claude Code"
  run "$cmd" install || { echo "'$cmd install' failed; run it again by hand" >&2; exit 1; }
}

add_tool_bin_to_path
if [ "$MODE" = install ] && command -v "$cmd" >/dev/null 2>&1; then
  echo "already installed: $cmd ($(command -v "$cmd"))"
  # Second half only: a run killed between the two steps finishes here.
  if command -v claude >/dev/null 2>&1 && [ ! -e "$skill_file" ]; then skill_step; fi
  exit 0
fi

package_step
skill_step
