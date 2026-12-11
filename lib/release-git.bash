# shellcheck shell=bash
# =============================================================================
# File:        lib/release-git.bash
# =============================================================================
#
# DESCRIPTION: The git operations create_release.sh depends on, kept in one
#   place so a broken git is found before a step that cannot be undone.
#
#   The reason it exists: on macOS /usr/bin/git is a stub that hands over to
#   the git inside Xcode or the Command Line Tools. After an Xcode update that
#   git refuses to run until its license is accepted (exit 69), and `have git`
#   still says yes, because the stub is on PATH. A release that died that way
#   half-way through left its pull request merged on GitHub, with nothing
#   tagged, and a re-run then reported "not a git repository" because it
#   hid git's own message.
#
#   Needs die, err and info from lib/common.bash. Holds no state and changes
#   nothing: it only runs `git --version`.
#
# FUNCTIONS:
#   release_git_check
#                            Run `git --version` with stdin closed. Return 0
#                            when git runs. Otherwise print git's own message
#                            and its exit status to stderr, set
#                            RELEASE_GIT_ERROR to that message, and return 1.
#                            stdin is /dev/null so a stub that prompts for a
#                            license cannot wait for an answer.
#   release_git_require STATE
#                            release_git_check, then die when it fails. STATE is
#                            one sentence saying what was and was not done, so
#                            the reader knows what is left behind. The message
#                            carries git's own text and how to fix it.
#
# =============================================================================

RELEASE_GIT_ERROR=""

release_git_check() {
    local rc=0
    RELEASE_GIT_ERROR="$(git --version </dev/null 2>&1)" || rc=$?
    [ "$rc" -eq 0 ] && return 0
    [ -n "$RELEASE_GIT_ERROR" ] || RELEASE_GIT_ERROR="(git printed nothing)"
    RELEASE_GIT_ERROR="$RELEASE_GIT_ERROR
(exit status $rc)"
    return 1
}

release_git_require() {
    local state="$1"
    release_git_check && return 0
    die "git does not run, so this release cannot continue.
$(printf '%s\n' "$RELEASE_GIT_ERROR" | sed 's/^/       git: /')
       $state
       The known cause on a Mac: an Xcode update whose license was not accepted.
       Either accept it:  sudo xcodebuild -license accept
       or install a git that Xcode does not own:  tools/install_git.sh
       Then run ./create_release.sh again."
}
