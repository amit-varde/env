#!/usr/bin/env bash
# -----------------------------------------------------------------------------
# File: env/tests/test-install-graphify.sh
# Description: tools/install_graphify.sh installs graphify with uv or pipx,
#              registers its Claude Code skill, leaves what is there alone, and
#              finishes a half-done install.
# -----------------------------------------------------------------------------
# uv, pipx, graphify, claude and python3 are fakes on PATH. Each logs every call
# and keeps what it "installed" as files under the temp folder, so nothing is
# installed or downloaded. The fakes come first on PATH and the rest of PATH is
# /usr/bin:/bin, so a real uv, pipx or graphify on the machine is never run.
#
# State (under $T/state): installed (graphify is on PATH), py-old (python3 is
# older than config says), fail-tool (uv/pipx fail), no-path (the install does
# not put graphify on PATH).
#
# Usage: tests/test-install-graphify.sh
# Exit:  0 all checks passed, 1 a check failed
# -----------------------------------------------------------------------------
# shellcheck disable=SC2016,SC2034  # check() evals the single-quoted conditions, which read these variables
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
S="$REPO/tools/install_graphify.sh"
export BU="$REPO"

TMP_BASE="${TMPDIR:-/tmp}"; TMP_BASE="${TMP_BASE%/}"
T="$(mktemp -d "$TMP_BASE/install-graphify-test.XXXXXX")" || { echo "cannot create a temp dir" >&2; exit 1; }
trap 'rm -rf "$T"' EXIT
export HOME="$T/home"
mkdir -p "$HOME" "$T/bin" "$T/uvbin" "$T/pipxbin" "$T/state"
unset CLAUDE_CONFIG_DIR

# make-graphify DIR: puts the fake graphify into DIR, as uv or pipx puts the real
# one into its bin dir. "graphify install" writes the skill file. The fakes call
# it by absolute path, so they still work when copied into another PATH folder.
cat > "$T/bin/make-graphify" <<EOS
#!/bin/sh
cat > "\$1/graphify" <<'INNER'
#!/bin/sh
echo "graphify \$*" >> "$T/calls.log"
case "\$1" in
  install) mkdir -p "$HOME/.claude/skills/graphify"; : > "$HOME/.claude/skills/graphify/SKILL.md" ;;
esac
exit 0
INNER
chmod +x "\$1/graphify"
EOS
# uv: tool install [--reinstall] PKG, tool upgrade PKG, tool dir --bin.
cat > "$T/bin/uv" <<EOS
#!/bin/sh
echo "uv \$*" >> "$T/calls.log"
[ -f "$T/state/fail-tool" ] && exit 1
case "\$*" in
  "tool dir --bin") echo "$T/uvbin" ;;
  "tool install "*|"tool upgrade "*) [ -f "$T/state/no-path" ] || "$T/bin/make-graphify" "$T/uvbin" ;;
esac
exit 0
EOS
# pipx: install PKG, upgrade PKG, reinstall PKG, environment --value PIPX_BIN_DIR.
cat > "$T/bin/pipx" <<EOS
#!/bin/sh
echo "pipx \$*" >> "$T/calls.log"
[ -f "$T/state/fail-tool" ] && exit 1
case "\$*" in
  "environment --value PIPX_BIN_DIR") echo "$T/pipxbin" ;;
  install*|upgrade*|reinstall*) [ -f "$T/state/no-path" ] || "$T/bin/make-graphify" "$T/pipxbin" ;;
esac
exit 0
EOS
printf '#!/bin/sh\nexit 0\n' > "$T/bin/claude"
# python3: exits 1 (too old) when state/py-old exists, else 0; --version prints one.
cat > "$T/bin/python3" <<EOS
#!/bin/sh
case "\$*" in *--version*) echo "Python 3.9.0"; exit 0 ;; esac
[ -f "$T/state/py-old" ] && exit 1
exit 0
EOS
chmod +x "$T/bin/make-graphify" "$T/bin/uv" "$T/bin/pipx" "$T/bin/claude" "$T/bin/python3"

pass=0; fail=0
check() {
  if eval "$2"; then echo "  ok   $1"; pass=$((pass + 1))
  else
    echo "  FAIL $1"; fail=$((fail + 1))
    printf '%s\n' "rc=${rc:-n/a}" "${out:-}" | tail -10 | sed 's/^/       | /'
  fi
}
contains() { case "$1" in *"$2"*) return 0 ;; esac; return 1; }
logged() { grep -qxF -- "$1" "$T/calls.log" 2>/dev/null; }
# changes: calls that install, upgrade or register something (not "tool dir --bin").
changes() { grep -cE '^(uv tool (install|upgrade)|pipx (install|upgrade|reinstall)|graphify install)' "$T/calls.log" 2>/dev/null || true; }
reset() { rm -rf "$T"/calls.log "$T"/state/* "$T"/uvbin/* "$T"/pipxbin/* "$HOME/.claude"; }
forget_calls() { rm -f "$T/calls.log"; }
# run ARGS...: with every fake. The uv bin dir is not on PATH: the installer has
# to find it itself, as it must after a first `uv tool install`.
run() { out="$(PATH="$T/bin:/usr/bin:/bin" bash "$S" "$@" 2>&1)"; rc=$?; }

echo "a fresh machine, with uv"
reset; run
check "it exits 0"                                '[ "$rc" -eq 0 ]'
check "the package is installed by its PyPI name" 'logged "uv tool install graphifyy"'
check "the skill is registered"                   'logged "graphify install"'
check "the skill file exists"                     '[ -e "$HOME/.claude/skills/graphify/SKILL.md" ]'

echo "run again"
forget_calls; run
check "it exits 0 and says already installed"     '[ "$rc" -eq 0 ] && contains "$out" "already installed"'
check "it changes nothing"                        '[ "$(changes)" -eq 0 ]'

echo "killed between the two steps (package there, no skill)"
reset; run; rm -rf "$HOME/.claude"; forget_calls; run
check "it exits 0"                                '[ "$rc" -eq 0 ]'
check "only the skill step runs"                  'logged "graphify install" && ! logged "uv tool install graphifyy"'

echo "no claude"
reset; mkdir -p "$T/noclaude"; cp "$T/bin/uv" "$T/noclaude/uv"
out="$(PATH="$T/noclaude:/usr/bin:/bin" bash "$S" 2>&1)"; rc=$?
check "it exits 0 and skips the skill, naming the fix" '[ "$rc" -eq 0 ] && contains "$out" "skipping the /graphify skill" && contains "$out" "env-install graphify --mode update"'
check "the package is installed, graphify install did not run" 'logged "uv tool install graphifyy" && ! logged "graphify install"'

echo "update"
reset; run; forget_calls; run --update
check "it upgrades the package"                   'logged "uv tool upgrade graphifyy"'
check "it refreshes the skill"                    'logged "graphify install"'

echo "reinstall"
reset; run; forget_calls; run --reinstall
check "it reinstalls the package"                 'logged "uv tool install --reinstall graphifyy"'
check "it refreshes the skill"                    'logged "graphify install"'

echo "pipx, no uv"
reset; mkdir -p "$T/p"; cp "$T/bin/pipx" "$T/bin/claude" "$T/bin/python3" "$T/p/"
out="$(PATH="$T/p:/usr/bin:/bin" bash "$S" 2>&1)"; rc=$?
check "it exits 0"                                '[ "$rc" -eq 0 ]'
check "pipx installs the package"                 'logged "pipx install graphifyy"'
check "the skill is registered through the pipx bin dir" 'logged "graphify install"'
reset; touch "$T/state/py-old"
out="$(PATH="$T/p:/usr/bin:/bin" bash "$S" 2>&1)"; rc=$?
check "an old python3 stops pipx before it installs" '[ "$rc" -eq 1 ] && contains "$out" "3.11.5" && ! logged "pipx install graphifyy"'

echo "neither uv nor pipx"
reset; mkdir -p "$T/none"; out="$(PATH="$T/none:/usr/bin:/bin" bash "$S" 2>&1)"; rc=$?
check "it exits 1 and names both installers"     '[ "$rc" -eq 1 ] && contains "$out" "brew install uv" && contains "$out" "pipx"'
out="$(PATH="$T/none:/usr/bin:/bin" bash "$S" --dry-run 2>&1)"; rc=$?
check "--dry-run exits 0 and prints the uv plan" '[ "$rc" -eq 0 ] && contains "$out" "[dry-run] uv tool install graphifyy"'

echo "failures"
reset; touch "$T/state/fail-tool"; run
check "a failing uv exits 1 and says to run again" '[ "$rc" -eq 1 ] && contains "$out" "run it again" && ! logged "graphify install"'
reset; touch "$T/state/no-path"; run
check "an install that leaves graphify off PATH exits 1 with the fix" '[ "$rc" -eq 1 ] && contains "$out" "uv tool update-shell"'

echo "dry run changes nothing"
reset; run --dry-run
check "no tool is called"                         '[ "$rc" -eq 0 ] && ! logged "uv tool install graphifyy" && [ ! -e "$HOME/.claude" ]'

echo "registration"
detect() { (PATH="$T/uvbin:/usr/bin:/bin"; . "$REPO/tools/detect.sh"; eval "$1"); }
check "graphify and caveman are in INSTALL_ORDER, after gu, caveman last" \
      '[ "$(detect "echo \"\${INSTALL_ORDER[*]}\"" | sed "s/.* gu //")" = "graphify caveman" ]'
reset; "$T/bin/make-graphify" "$T/uvbin"
check "tool_present sees graphify on PATH"        'detect "tool_present graphify"'
reset
check "tool_present is false when it is not there" '! detect "tool_present graphify"'
check "config/ai-tools.yaml names the PyPI package" '[ "$(detect "ai_tool_conf graphify.package")" = graphifyy ]'

echo
echo "passed: $pass, failed: $fail"
[ "$fail" -eq 0 ]
