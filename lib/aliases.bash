#!/usr/bin/env bash
# -----------------------------------------------------------------------------
# File: env/lib/aliases.bash
# Description: Aliases for BU utilities and project navigation
# -----------------------------------------------------------------------------
# This file is sourced by env.sh to provide short aliases for common commands
# -----------------------------------------------------------------------------

# -----------------------------------------------------------------------------
# Every FUNCTION this file defines must be named below, and every function must
# be defined BELOW this line. zsh expands aliases at PARSE time, so if an alias
# of the same name already exists -- from your ~/.zshrc.local, an old ~/.alias,
# or anything else -- then "name() {" does not merely warn. It is a parse error
# that ABORTS THE REST OF THIS FILE, silently costing you every alias defined
# below the failure. Clearing the alias first makes this file immune to whatever
# a machine already has, which is why the guard sits at the top: a function
# added anywhere further down is already covered.
# tests/test-alias.sh fails the build if a function here is missing from this
# list, so adding a function without guarding it cannot slip through.
# -----------------------------------------------------------------------------
unalias bckup so env-install pydev-install 2>/dev/null || true

alias up='cd ..'                                                       # Go up one directory

# =============================================================================
# SYSTEM UTILITIES - Terminal and system settings
# =============================================================================
alias c='clear'                                                        # Clear the terminal screen
alias cls='clear'                                                      # Clear the terminal screen (alternative)
alias x='exit'                                                         # Exit the terminal
alias showfiles='defaults write com.apple.finder AppleShowAllFiles YES; killall Finder'  # Show hidden files in Finder
alias hidefiles='defaults write com.apple.finder AppleShowAllFiles NO; killall Finder'   # Hide hidden files in Finder
alias cleanup='find . -name "*.DS_Store" -type f -delete'              # Remove .DS_Store files
alias pbps='pbpaste'                                                   # Paste from clipboard

# Create timestamped backup: bckup <label> <path>... -> backup-<label>-<ts>.tar.gz
# in the current directory. A function, not an alias: an alias cannot take
# positional parameters, and the one that used to live here smuggled them in by
# defining and calling an inner f(), which also leaked `out` into the shell.
bckup() {
    local out
    if [ "$#" -lt 2 ]; then
        echo "usage: bckup <label> <path>..." >&2
        return 2
    fi
    out="backup-$1-$(date +%Y-%m-%d-%H-%M-%S).tar.gz"
    shift
    tar -czf "$out" "$@"
}

# Reload shell config (detects current shell and sources appropriate config file)
so() {
  case "$SHELL" in
    */zsh)   source ~/.zshrc ;;
    */bash)  source ~/.bashrc ;;
    */csh)   source ~/.cshrc ;;
    *)       echo "ERROR: Unknown shell: $SHELL"; return 1 ;;
  esac
  echo "Reloaded $(basename "$SHELL") configuration"
}

# =============================================================================
# CACHE CLEANING - One-liner cleanup commands
# =============================================================================
alias pyclean='find . -type d -name "__pycache__" -exec rm -rf {} + 2>/dev/null; echo "Removed __pycache__ dirs"'  # Remove __pycache__ dirs
alias pipclean='pip cache purge'                                       # Clear pip cache
alias brewclean='brew cleanup -s'                                      # Clear Homebrew cache
# find, not rm with globs: zsh runs nothing at all if any one glob matches
# nothing. In . only; directories are skipped, and so are hidden files unless
# they end in ~. Takes no arguments. Checked by tests/test-clean-temp-files.sh.
alias clean-temp-files='find . -maxdepth 1 ! -type d \( -name "*~" -o ! -name ".*" \( -name "*.swp" -o -name "*.swo" -o -name "*.bak" -o -name "*.tmp" -o -name "*.orig" -o -name "*.rej" \) \) -delete'  # Remove backup and temporary files

# =============================================================================
# FILE & DIRECTORY MANIPULATION - Permissions and listing
# =============================================================================
alias lock='chmod -R 700'                                              # Lock files/directories (restrictive permissions 700)
alias unlock='chmod -R 755'                                            # Unlock files/directories (standard permissions 755)
alias mkexe='chmod -R 755'                                             # Make files executable
alias ll='ls -lart'                                                     # List files by modification time (oldest first)
alias la='ls -a'                                                       # List all files including hidden files
alias l1='ls -1'                                                       # List files in single column format
alias h='head -20'                                                     # Show first 20 lines of a file
alias t='tail -20'                                                     # Show last 20 lines of a file
alias m='more'                                                         # View file content page by page

# =============================================================================
# FILE & DIRECTORY OPS - Path resolution and file opening
# =============================================================================
alias o='fu-open'                                                        # Open files with default application

# =============================================================================
# APPLICATION SHORTCUTS - Quick launch applications - work on macs ons
# =============================================================================
alias code='open -a "Visual Studio Code.app"'                          # Open in VS Code (e.g. `code path/to/file`)
alias vscode='open -a "Visual Studio Code.app"'                        # Open in VS Code
alias cursor='cursor-ide'                                              # Open in Cursor, in IDE mode (see bin/cursor-ide)
alias gh-desktop='open -a "GitHub Desktop.app"'                        # Open GitHub Desktop
alias wrk='cd $WORK; pwd'
alias wsc='create-work-shortcuts'                                     # Desktop shortcut per project in $WORK

# =============================================================================
# TOOLS - install front doors (live in tools/, not bin/)
# =============================================================================
# env-install [all|missing|installed|update|reinstall|<tool>...] [options]
# A bare word is a shorthand: a tool name becomes --tool <name>, and the five
# words above become the matching selector and mode. Options are passed through,
# as is the value after --tool or --mode, so shorthands and options mix:
# "env-install gu --mode update" and "env-install --all --mode reinstall".
env-install() {
    local install="$BU/tools/install.sh" a value=0
    [ -x "$install" ] || { echo "Not found: $install" >&2; return 2; }
    if [ $# -eq 0 ]; then "$install"; return; fi
    local args=()
    for a in "$@"; do
        # The word after --tool or --mode belongs to that option.
        if [ "$value" -eq 1 ]; then args+=("$a"); value=0; continue; fi
        case "$a" in
            --tool|--mode) args+=("$a"); value=1 ;;
            all)       args+=(--all) ;;
            missing)   args+=(--missing) ;;
            installed) args+=(--installed) ;;
            update)    args+=(--installed --mode update) ;;
            reinstall) args+=(--all --mode reinstall) ;;
            -*) args+=("$a") ;;
            *) args+=(--tool "$a") ;;
        esac
    done
    "$install" "${args[@]}"
}
pydev-install() { "$BU/tools/install_pydev.sh" "$@"; }

# =============================================================================
# ENVIRONMENT - PATH and env inspection
# =============================================================================
alias chkpath='env-check-path'          # Check PATH entries
alias chkenv='env-check'                # Check environment variables
alias check-env='env-check'             # Same as env-check
alias check-path='env-check-path'       # Same as env-check-path
alias env-check-ld-library-path='env-check-path --var LD_LIBRARY_PATH'  # LD_LIBRARY_PATH entries + duplicates

# =============================================================================
# FILES - other names for bin/ commands
# =============================================================================
alias fu-unix2dos='fu-dos2unix --to-dos'                               # LF -> CRLF, in place

# =============================================================================
# GIT - other names for bin/ commands
# =============================================================================
# gu itself (status, push, update, pull requests, worktrees ...) comes from
# amit-varde/good-utils: run `gu help`, or the /gu:* skills in Claude Code. The
# wt* names below are env's own short spellings of `gu worktree`.
# Install or update it with: env-install gu
alias wt='gu worktree'                                                 # Worktrees: wt --list|--add|--move|--remove|--cleanup|--reset (docs/worktree-flow.md)
alias wt-list='gu worktree --list --fetch --gh'                        # Every worktree of this repo, with merged / squash-merged notes
alias wt-add='gu worktree --add'                                       # wt-add <repo> <branch> [--name N] | wt-add <repo> --pr <n>
alias wt-mv='gu worktree --move'                                       # wt-mv <path> <new-name> [--branch]
alias wt-rm='gu worktree --remove --delete-branch'                     # wt-rm <path>: remove, and its branch if merged
alias wt-cleanup='gu worktree --cleanup'                               # List worktrees safe to delete (clean + merged, stale); --apply removes
alias wt-reset='gu worktree --reset'                                   # Plan moving stray worktrees into <repo>/.claude/worktrees; --apply moves
