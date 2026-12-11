#!/usr/bin/env bash
# -----------------------------------------------------------------------------
# File: env/tests/test-install-git.sh
# Description: tools/install_git.sh installs Homebrew's git on macOS, even when
#              /usr/bin/git (the Xcode stub) is on PATH, and is idempotent.
# -----------------------------------------------------------------------------
# The trap under test: the shared install_formula helper asks `command -v git`,
# finds the Xcode stub at /usr/bin/git and reports "already installed" without
# installing anything. So the tests put a git stub that always fails (exit 69,
# like the Xcode stub after an update) on PATH, with no Homebrew git, and check
# that install_git.sh still runs `brew install git`.
#
# Nothing is installed for real. `brew` and `uname` are fakes on PATH: the brew
# stub keeps its "installed" state as a file under $T/prefix/bin/git and logs
# every call to $T/brew.log; the uname stub answers Darwin or Linux from
# $T/os, so one runner covers both paths.
#
# Skipped, with a note, when a real Homebrew is installed in its default
# location: install_git.sh looks there when brew is not on PATH, so the
# "Homebrew missing" check could not be hermetic.
#
# Usage: tests/test-install-git.sh
# Exit:  0 all checks passed, 1 a check failed
# -----------------------------------------------------------------------------
# shellcheck disable=SC2016,SC2034  # check() evals the single-quoted conditions, which read these variables
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
S="$REPO/tools/install_git.sh"
# The scripts under test resolve the repo from $BU; pin it to this checkout.
export BU="$REPO"

TMP_BASE="${TMPDIR:-/tmp}"; TMP_BASE="${TMP_BASE%/}"
T="$(mktemp -d "$TMP_BASE/install-git-test.XXXXXX")" || { echo "cannot create a temp dir" >&2; exit 1; }
trap 'rm -rf "$T"' EXIT
export HOME="$T/home"
mkdir -p "$HOME" "$T/bin" "$T/stub" "$T/prefix/bin"

# The Xcode stub: present on PATH, refuses to run.
printf '#!/bin/sh\necho "xcode-select: error: stub, refusing to run" >&2\nexit 69\n' > "$T/stub/git"
# uname: Darwin or Linux from $T/os; every other question goes to the real one.
cat > "$T/bin/uname" <<EOS
#!/bin/sh
if [ "\$1" = "-s" ]; then cat "$T/os"; exit 0; fi
exec /usr/bin/uname "\$@" 2>/dev/null || exec /bin/uname "\$@"
EOS
# brew: --prefix, list, install, upgrade, reinstall, outdated. Behaviour knobs:
# $T/upgrade-rc (exit code of upgrade, default 0), $T/outdated (output of outdated).
cat > "$T/bin/brew" <<EOS
#!/bin/sh
echo "\$*" >> "$T/brew.log"
case "\$1" in
  --prefix)  echo "$T/prefix" ;;
  list)      [ -x "$T/prefix/bin/git" ] ;;
  install|reinstall)
             printf '#!/bin/sh\necho "git version 2.99.0"\n' > "$T/prefix/bin/git"
             chmod +x "$T/prefix/bin/git" ;;
  upgrade)   exit "\$(cat "$T/upgrade-rc" 2>/dev/null || echo 0)" ;;
  outdated)  cat "$T/outdated" 2>/dev/null; exit 0 ;;
esac
exit 0
EOS
chmod +x "$T/stub/git" "$T/bin/uname" "$T/bin/brew"

pass=0; fail=0; skipped=0
check() {
  if eval "$2"; then echo "  ok   $1"; pass=$((pass + 1))
  else echo "  FAIL $1"; fail=$((fail + 1)); fi
}
contains() { case "$1" in *"$2"*) return 0 ;; esac; return 1; }
brewlog() { cat "$T/brew.log" 2>/dev/null; }
reset_brew() { rm -f "$T/brew.log" "$T/prefix/bin/git" "$T/upgrade-rc" "$T/outdated"; }
# run_s ARGS...: run the installer with the fakes first on PATH, stub git after them.
run_s() { PATH="$T/bin:$T/stub:/usr/bin:/bin" bash "$S" "$@" 2>&1; }

echo Darwin > "$T/os"

echo "macOS: the Xcode stub is not mistaken for git"
reset_brew
out="$(run_s)"; rc=$?
check "git on PATH is the failing stub, so command -v finds it" '[ "$(PATH="$T/bin:$T/stub:/usr/bin:/bin" command -v git)" = "$T/stub/git" ]'
check "with only the stub present, it installs (not 'already installed')" '[ "$rc" -eq 0 ] && contains "$out" "installing git" && ! contains "$out" "already installed"'
check "it ran brew install git" 'contains "$(brewlog)" "install git"'
check "Homebrew's git now exists under the brew prefix" '[ -x "$T/prefix/bin/git" ]'
check "it warns that PATH still finds the stub first" 'contains "$out" "on your PATH is $T/stub/git"'

echo "macOS: idempotent"
: > "$T/brew.log"
out="$(run_s)"; rc=$?
check "a second run says already installed, with the Homebrew path" '[ "$rc" -eq 0 ] && contains "$out" "already installed: git ($T/prefix/bin/git)"'
check "a second run changes nothing: no install, upgrade or reinstall" '! brewlog | grep -qE "^(install|upgrade|reinstall)"'

echo "macOS: modes"
: > "$T/brew.log"
out="$(run_s --update)"; rc=$?
check "--update runs brew upgrade git" '[ "$rc" -eq 0 ] && contains "$(brewlog)" "upgrade git"'
echo 1 > "$T/upgrade-rc"; : > "$T/outdated"
out="$(run_s --update)"; rc=$?
check "--update: brew exits 1 but nothing is outdated => already current, exit 0" '[ "$rc" -eq 0 ] && contains "$out" "already current: git"'
echo "git 2.99.0 < 3.0.0" > "$T/outdated"
out="$(run_s --update)"; rc=$?
check "--update: brew fails and git is outdated => exit 1, not 'current'" '[ "$rc" -eq 1 ] && ! contains "$out" "already current"'
rm -f "$T/upgrade-rc" "$T/outdated"
: > "$T/brew.log"
out="$(run_s --reinstall)"; rc=$?
check "--reinstall runs brew reinstall git" '[ "$rc" -eq 0 ] && contains "$(brewlog)" "reinstall git"'

reset_brew
out="$(run_s --update)"; rc=$?
check "--update with Homebrew's git missing installs it (the stub does not count as current)" '[ "$rc" -eq 0 ] && contains "$out" "nothing to update" && contains "$(brewlog)" "install git" && ! contains "$out" "already current"'
reset_brew
out="$(run_s --reinstall)"; rc=$?
check "--reinstall with Homebrew's git missing installs it" '[ "$rc" -eq 0 ] && contains "$(brewlog)" "install git" && ! contains "$(brewlog)" "reinstall git"'

echo "macOS: --dry-run"
reset_brew
out="$(run_s --dry-run)"; rc=$?
check "--dry-run prints the brew command" '[ "$rc" -eq 0 ] && contains "$out" "[dry-run] brew install git"'
check "--dry-run installs nothing" '! brewlog | grep -q "^install" && [ ! -e "$T/prefix/bin/git" ]'

echo "macOS: Homebrew missing"
if [ -x /opt/homebrew/bin/brew ] || [ -x /usr/local/bin/brew ]; then
  echo "  skip a real Homebrew is installed, so 'missing' cannot be tested hermetically"
  skipped=$((skipped + 1))
else
  mkdir -p "$T/nobrew"; cp "$T/bin/uname" "$T/nobrew/uname"
  out="$(PATH="$T/nobrew:$T/stub:/usr/bin:/bin" bash "$S" 2>&1)"; rc=$?
  check "no Homebrew: exit 1 and it names tools/install_homebrew.sh" '[ "$rc" -eq 1 ] && contains "$out" "tools/install_homebrew.sh"'
  out="$(PATH="$T/nobrew:$T/stub:/usr/bin:/bin" bash "$S" --dry-run 2>&1)"; rc=$?
  check "no Homebrew and --dry-run: still prints the command, exit 0" '[ "$rc" -eq 0 ] && contains "$out" "[dry-run] brew install git"'
fi

echo "detection (tools/detect.sh)"
detect() { PATH="$T/bin:$T/stub:/usr/bin:/bin" bash -c '. "'"$REPO"'/tools/detect.sh"; '"$1" 2>/dev/null; }
reset_brew
detect 'tool_present git'; rc=$?
check "macOS: only the Xcode stub => git is NOT present" '[ "$rc" -ne 0 ]'
check "macOS: only the stub => version is empty" '[ -z "$(detect "tool_version git")" ]'
: > "$T/brew.log"; printf '#!/bin/sh\necho "git version 2.99.0"\n' > "$T/prefix/bin/git"; chmod +x "$T/prefix/bin/git"
detect 'tool_present git'; rc=$?
check "macOS: Homebrew's git => present" '[ "$rc" -eq 0 ]'
check "macOS: version comes from Homebrew's git" '[ "$(detect "tool_version git")" = "2.99.0" ]'
check "git is in INSTALL_ORDER, after homebrew and before oh_my_zsh" '[ "$(detect "echo \"\${INSTALL_ORDER[*]}\"" | sed -n "s/.*\(homebrew git\).*/\1/p")" = "homebrew git" ] && contains "$(detect "echo \"\${INSTALL_ORDER[*]}\"")" "git sqlite3 oh_my_zsh"'
out="$(PATH="$T/bin:$T/stub:/usr/bin:/bin" bash "$REPO/tools/install.sh" --list 2>&1)"
check "install.sh --list shows git" 'echo "$out" | grep -qE "^ *git( |$)"'

echo "Linux: the system package manager path"
echo Linux > "$T/os"
reset_brew
cat > "$T/stub/git" <<'EOS'
#!/bin/sh
echo "git version 2.43.0"
EOS
out="$(run_s)"; rc=$?
check "Linux: git on PATH => already installed, brew never called" '[ "$rc" -eq 0 ] && contains "$out" "already installed: git" && [ ! -s "$T/brew.log" ]'
check "Linux: detect finds git on PATH and its version" '[ "$(detect "tool_present git && tool_version git")" = "2.43.0" ]'

echo "install_formula is unchanged for other tools"
printf '#!/bin/sh\necho "version: 9"\n' > "$T/stub/shellcheck"; chmod +x "$T/stub/shellcheck"
echo Darwin > "$T/os"
out="$(PATH="$T/bin:$T/stub:/usr/bin:/bin" bash "$REPO/tools/install_shellcheck.sh" 2>&1)"; rc=$?
check "shellcheck on PATH is still reported as already installed" '[ "$rc" -eq 0 ] && contains "$out" "already installed: shellcheck"'

echo
echo "$pass passed, $fail failed, $skipped skipped"
[ "$fail" -eq 0 ]
