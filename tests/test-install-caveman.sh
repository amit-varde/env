#!/usr/bin/env bash
# -----------------------------------------------------------------------------
# File: env/tests/test-install-caveman.sh
# Description: tools/install_caveman.sh runs caveman's own installer through npx,
#              only with Node 22.13 or newer and a terminal, and leaves an
#              installed caveman alone.
# -----------------------------------------------------------------------------
# node, npx and caveman are fakes on PATH, put first on a PATH whose rest is
# /usr/bin:/bin, so a real node or npx is never run and nothing is downloaded.
# node prints the version in state/node-version. npx logs its arguments.
# The terminal is a file named by INSTALL_TTY_DEVICE (a file that exists is "a
# terminal"; a path that does not exist is "no terminal"), so the test needs no
# pty. HOME is empty, so an nvm on the machine is never loaded.
#
# Usage: tests/test-install-caveman.sh
# Exit:  0 all checks passed, 1 a check failed
# -----------------------------------------------------------------------------
# shellcheck disable=SC2016,SC2034  # check() evals the single-quoted conditions, which read these variables
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
S="$REPO/tools/install_caveman.sh"
export BU="$REPO"

TMP_BASE="${TMPDIR:-/tmp}"; TMP_BASE="${TMP_BASE%/}"
T="$(mktemp -d "$TMP_BASE/install-caveman-test.XXXXXX")" || { echo "cannot create a temp dir" >&2; exit 1; }
trap 'rm -rf "$T"' EXIT
export HOME="$T/home"
mkdir -p "$HOME" "$T/bin" "$T/state"
: > "$T/tty"
unset NVM_DIR

cat > "$T/bin/node" <<EOS
#!/bin/sh
echo "v\$(cat "$T/state/node-version")"
EOS
cat > "$T/bin/npx" <<EOS
#!/bin/sh
echo "npx \$*" >> "$T/calls.log"
[ -f "$T/state/fail-npx" ] && exit 1
exit 0
EOS
cat > "$T/bin/caveman" <<EOS
#!/bin/sh
echo "caveman \$*" >> "$T/calls.log"
EOS
chmod +x "$T/bin/node" "$T/bin/npx" "$T/bin/caveman"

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
reset() { rm -rf "$T/calls.log" "$T"/state/*; echo 22.14.0 > "$T/state/node-version"; mkdir -p "$T/cave"; rm -f "$T/cave/caveman"; }
# run ARGS...: the fakes, no caveman, a terminal. runc: with caveman on PATH.
run()  { out="$(PATH="$T/bin:/usr/bin:/bin" INSTALL_TTY_DEVICE="$T/tty" bash "$S" 2>&1)"; rc=$?; }
# without_caveman: a PATH copy of the fakes with no caveman in it.
mkdir -p "$T/nocave"; cp "$T/bin/node" "$T/bin/npx" "$T/nocave/"
run_nc() { out="$(PATH="$T/nocave:/usr/bin:/bin" INSTALL_TTY_DEVICE="${TTY:-$T/tty}" bash "$S" 2>&1)"; rc=$?; }
run_nn() { out="$(PATH="$T/none:/usr/bin:/bin" INSTALL_TTY_DEVICE="$T/tty" bash "$S" "$@" 2>&1)"; rc=$?; }
mkdir -p "$T/none"

echo "a fresh machine"
reset; run_nc
check "it exits 0"                                 '[ "$rc" -eq 0 ]'
check "it runs upstream's installer, @latest"      'logged "npx @caveman-ai/cli@latest"'

echo "caveman is already there"
reset; run
check "it exits 0 and says already installed"      '[ "$rc" -eq 0 ] && contains "$out" "already installed"'
check "it runs nothing"                            '[ ! -e "$T/calls.log" ]'

echo "update and reinstall run the same command again"
reset; out="$(PATH="$T/bin:/usr/bin:/bin" INSTALL_TTY_DEVICE="$T/tty" bash "$S" --update 2>&1)"; rc=$?
check "update exits 0 and runs npx"                '[ "$rc" -eq 0 ] && logged "npx @caveman-ai/cli@latest"'
reset; out="$(PATH="$T/bin:/usr/bin:/bin" INSTALL_TTY_DEVICE="$T/tty" bash "$S" --reinstall 2>&1)"; rc=$?
check "reinstall exits 0 and runs npx"             '[ "$rc" -eq 0 ] && logged "npx @caveman-ai/cli@latest"'

echo "Node"
reset; run_nn
check "no node: exit 1, and it names nvm"          '[ "$rc" -eq 1 ] && contains "$out" "env-install nvm" && [ ! -e "$T/calls.log" ]'
reset; echo 22.12.0 > "$T/state/node-version"; run_nc
check "Node 22.12 is too old: exit 1, nothing run" '[ "$rc" -eq 1 ] && contains "$out" "22.13.0" && [ ! -e "$T/calls.log" ]'
reset; echo 22.13.0 > "$T/state/node-version"; run_nc
check "Node 22.13.0 is enough"                     '[ "$rc" -eq 0 ] && logged "npx @caveman-ai/cli@latest"'
reset; echo 24.1.0 > "$T/state/node-version"; run_nc
check "a newer major is enough"                    '[ "$rc" -eq 0 ]'
reset; echo 8.19.0 > "$T/state/node-version"; run_nc
check "8.19 is not mistaken for newer than 22.13"  '[ "$rc" -eq 1 ]'

echo "no terminal"
reset; TTY="$T/no-such-tty" run_nc
check "exit 3 (skipped), with the command to run by hand" '[ "$rc" -eq 3 ] && contains "$out" "npx @caveman-ai/cli@latest" && [ ! -e "$T/calls.log" ]'

echo "npx fails"
reset; touch "$T/state/fail-npx"; run_nc
check "exit 1 and it says to run again"            '[ "$rc" -eq 1 ] && contains "$out" "run it again"'

echo "dry run"
reset; run_nn --dry-run
check "exit 0 with no node, no terminal and no call" '[ "$rc" -eq 0 ] && contains "$out" "[dry-run] npx @caveman-ai/cli@latest" && [ ! -e "$T/calls.log" ]'

echo "registration"
detect() { (PATH="$T/bin:/usr/bin:/bin"; . "$REPO/tools/detect.sh"; eval "$1"); }
check "caveman is the last tool in INSTALL_ORDER"  '[ "$(detect "echo \"\${INSTALL_ORDER[*]}\"" | sed "s/.* //")" = caveman ]'
check "tool_present sees caveman on PATH"          'detect "tool_present caveman"'
check "tool_present is false without it"           '! (PATH="$T/nocave:/usr/bin:/bin"; . "$REPO/tools/detect.sh"; tool_present caveman)'
check "config/ai-tools.yaml asks for @latest"      '[ "$(detect "ai_tool_conf caveman.package")" = "@caveman-ai/cli@latest" ]'

echo
echo "passed: $pass, failed: $fail"
[ "$fail" -eq 0 ]
