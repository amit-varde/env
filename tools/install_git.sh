#!/usr/bin/env bash
# =============================================================================
# File:        tools/install_git.sh
# =============================================================================
#
# DESCRIPTION: Install git. Safe to re-run: a second run changes nothing and
#   says so.
#
#   macOS: Homebrew's git (`brew install git`). It does NOT use whatever
#     `command -v git` finds. On macOS that is /usr/bin/git, a stub that
#     belongs to the Xcode Command Line Tools: it exists on a machine with no
#     git at all, and after an Xcode update it refuses to run until the licence
#     is accepted or the tools are reinstalled. The shared install_formula
#     helper would see the stub and report "already installed", so this script
#     checks Homebrew's own copy ($(brew --prefix)/bin/git) instead. Only
#     git is checked this way; install_formula is unchanged for the others.
#   Linux: the system package manager (apt/dnf/yum/pacman, needs root), as for
#     every other installer. There /usr/bin/git is the real git.
#
# USAGE:       tools/install_git.sh [--dry-run] [--update | --reinstall]
#                (normally run through tools/install.sh --tool git)
#   (default)    install when missing, otherwise leave it alone
#   --update     brew upgrade git (apt/dnf/yum/pacman upgrade on Linux)
#   --reinstall  brew reinstall git (same version, rebuilt)
#   --dry-run    print the commands, change nothing
#
# AFTER IT RUNS (macOS): `command -v git` is only Homebrew's git when its bin
#   directory comes before /usr/bin on PATH. This script never edits a shell
#   startup file; it prints a warning when the order is wrong, and
#   `eval "$(brew shellenv)"` (what env.sh's init-paths does) fixes it.
#
# EXIT:        0 installed, already installed, or already current
#              1 failed (Homebrew missing, brew or the package manager failed,
#                no root on Linux)
#
# FAILURE MODES AND STATE LEFT BEHIND:
#   - Homebrew missing (macOS): nothing is changed; the message names
#     tools/install_homebrew.sh.
#   - brew install/upgrade/reinstall interrupted or failed: Homebrew leaves its
#     own state (Cellar, lock files under $(brew --prefix)/var/homebrew). This
#     script writes no state of its own, so re-running it is the recovery:
#     `brew install git` resumes, `brew doctor` explains a stuck lock.
#   - The Xcode stub is never touched, moved or removed.
#
# =============================================================================
set -u
. "$(dirname "$0")/lib.sh"
parse_mode "$@"

# Linux: the generic helpers are right, because the git on PATH is the
# distribution's own package.
if [ "$OS_NAME" != mac ]; then
  case "$MODE" in
    update)    update_formula git git ;;
    reinstall) reinstall_formula git ;;
    *)         install_formula git git ;;
  esac
  exit $?
fi

ensure_brew || exit 1

# warn_path_order: after a real install, say so when `git` still resolves to
# something other than Homebrew's copy. Information only; never fails the run.
warn_path_order() {
  local brew_git on_path
  [ "$DRY" -eq 0 ] || return 0
  brew_git="$(brew_bin_path git)" || return 0
  on_path="$(command -v git 2>/dev/null || true)"
  if [ "$on_path" != "$brew_git" ]; then
    echo "note: 'git' on your PATH is ${on_path:-not found}, not $brew_git."
    echo "      Put $(dirname "$brew_git") before /usr/bin on PATH: eval \"\$($(command -v brew || echo brew) shellenv)\""
  fi
}

# Installed means Homebrew's formula is there AND its binary runs from the
# prefix. brew_has alone can be true for a half-removed keg; the binary check
# is the one the rest of the toolchain depends on.
if brew_bin_path git >/dev/null && brew_has formula git; then
  have_brew_git=1
else
  have_brew_git=0
fi

case "$MODE" in
  update)
    if [ "$have_brew_git" -eq 0 ]; then
      echo "Homebrew's git is not installed, so there is nothing to update: installing it instead."
      echo "installing git"
      run brew install git || exit $?
    else
      echo "updating git"
      if ! run brew upgrade git; then
        # Some brew versions exit non-zero for "already up-to-date". Only call
        # it current when brew itself reports nothing outdated.
        if [ -z "$(brew outdated --formula git 2>/dev/null)" ]; then
          echo "already current: git ($(brew_bin_path git))"
          exit 0
        fi
        exit 1
      fi
    fi
    ;;
  reinstall)
    if [ "$have_brew_git" -eq 0 ]; then
      echo "Homebrew's git is not installed, so there is nothing to rebuild: installing it instead."
      echo "installing git"
      run brew install git || exit $?
    else
      echo "reinstalling git"
      run brew reinstall git || exit $?
    fi
    ;;
  *)
    if [ "$have_brew_git" -eq 1 ]; then
      echo "already installed: git ($(brew_bin_path git))"
      warn_path_order
      exit 0
    fi
    echo "installing git"
    run brew install git || exit $?
    ;;
esac
warn_path_order
exit 0
